#include <cmath>
#include <cinttypes>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <climits>
#include <fstream>
#include <sstream>
#include <string>
#include <vector>

#include <sys/stat.h>
#include <unistd.h>

#include "lua.h"
#include "lualib.h"
#include "luacode.h"

namespace {

constexpr int kMaxJsonDepth = 64;
constexpr size_t kMaxModuleBytes = 4 * 1024 * 1024;
constexpr const char* kModulesRegKey = "__bolts_modules";
constexpr const char* kLoadingRegKey = "__bolts_loading";

struct LuauHost {
    lua_State* L = nullptr;
    std::string root_dir;
    std::string last_out;
    std::string last_err;
};

std::string canonicalize_dir(const std::string& path) {
    if (path.empty()) {
        return {};
    }
    char resolved[PATH_MAX];
    if (realpath(path.c_str(), resolved) == nullptr) {
        return {};
    }
    struct stat st;
    if (stat(resolved, &st) != 0 || !S_ISDIR(st.st_mode)) {
        return {};
    }
    std::string out(resolved);
    while (out.size() > 1 && out.back() == '/') {
        out.pop_back();
    }
    return out;
}

bool is_regular_file(const std::string& path) {
    struct stat st;
    return stat(path.c_str(), &st) == 0 && S_ISREG(st.st_mode);
}

bool has_suffix(const std::string& s, const char* suffix) {
    size_t slen = std::strlen(suffix);
    return s.size() >= slen && s.compare(s.size() - slen, slen, suffix) == 0;
}

bool validate_rel_module_path(const std::string& raw, std::string& clean_out, std::string& err_out) {
    if (raw.empty()) {
        err_out = "require path must not be empty";
        return false;
    }
    if (raw.find('\0') != std::string::npos) {
        err_out = "require path contains NUL byte";
        return false;
    }
    if (raw[0] == '/' || raw[0] == '\\') {
        err_out = "require path must be relative to config root: " + raw;
        return false;
    }
    if (raw.find('\\') != std::string::npos) {
        err_out = "require path must use '/' separators: " + raw;
        return false;
    }

    size_t pos = 0;
    while (raw.compare(pos, 2, "./") == 0) {
        pos += 2;
    }
    std::string rest = raw.substr(pos);
    if (rest.empty()) {
        err_out = "require path must name a module: " + raw;
        return false;
    }

    // Check every path segment for "..", ".", or empty segments.
    std::vector<std::string> parts;
    size_t start = 0;
    while (start <= rest.size()) {
        size_t slash = rest.find('/', start);
        std::string seg = (slash == std::string::npos) ? rest.substr(start) : rest.substr(start, slash - start);
        if (seg == "..") {
            err_out = "require path escapes config root: " + raw;
            return false;
        }
        if (!seg.empty() && seg != ".") {
            parts.push_back(seg);
        }
        if (slash == std::string::npos) {
            break;
        }
        start = slash + 1;
    }
    if (parts.empty()) {
        err_out = "require path must name a module: " + raw;
        return false;
    }

    clean_out.clear();
    for (size_t i = 0; i < parts.size(); ++i) {
        if (i > 0) clean_out.push_back('/');
        clean_out += parts[i];
    }
    return true;
}

bool resolve_module_file(const std::string& root_dir, const std::string& clean_rel, std::string& canonical_out, std::string& display_rel_out, std::string& err_out) {
    if (root_dir.empty()) {
        err_out = "require is disabled (no valid root_dir)";
        return false;
    }

    std::vector<std::string> candidates;
    if (has_suffix(clean_rel, ".luau") || has_suffix(clean_rel, ".lua")) {
        candidates.push_back(clean_rel);
    } else {
        candidates.push_back(clean_rel + ".luau");
        candidates.push_back(clean_rel + ".lua");
        candidates.push_back(clean_rel + "/init.luau");
    }

    std::string prefix = root_dir;
    if (prefix.back() != '/') {
        prefix.push_back('/');
    }

    for (const std::string& rel : candidates) {
        std::string joined = prefix + rel;
        char resolved[PATH_MAX];
        if (realpath(joined.c_str(), resolved) == nullptr) {
            continue;
        }
        std::string canon(resolved);
        if (canon.size() <= prefix.size() || canon.compare(0, prefix.size(), prefix) != 0) {
            err_out = "require path escapes config root via symlink: " + clean_rel;
            return false;
        }
        if (is_regular_file(canon)) {
            canonical_out = canon;
            display_rel_out = canon.substr(prefix.size());
            return true;
        }
    }

    err_out = "module not found: " + clean_rel;
    return false;
}

int bolts_err_handler(lua_State* L) {
    size_t len = 0;
    const char* msg = luaL_tolstring(L, 1, &len);
    std::string out(msg ? msg : "unknown error", len);
    const char* trace = lua_debugtrace(L);
    if (trace != nullptr && trace[0] != '\0') {
        out.push_back('\n');
        out.append(trace);
    }
    lua_pushlstring(L, out.data(), out.size());
    return 1;
}

int bolts_require(lua_State* L) {
    auto* host = static_cast<LuauHost*>(lua_touserdata(L, lua_upvalueindex(1)));
    size_t path_len = 0;
    const char* path_ptr = luaL_checklstring(L, 1, &path_len);
    std::string raw(path_ptr, path_len);

    std::string clean_rel;
    std::string err;
    if (!validate_rel_module_path(raw, clean_rel, err)) {
        luaL_errorL(L, "%s", err.c_str());
    }

    if (clean_rel == "bolts" || clean_rel == "bolts.luau" || clean_rel == "@bolts") {
        lua_getglobal(L, "bolts");
        if (lua_istable(L, -1)) {
            return 1;
        }
        lua_pop(L, 1);
    }

    std::string canonical;
    std::string display_rel;
    if (!resolve_module_file(host->root_dir, clean_rel, canonical, display_rel, err)) {
        luaL_errorL(L, "%s", err.c_str());
    }

    // Check module cache.
    lua_getfield(L, LUA_REGISTRYINDEX, kModulesRegKey);
    lua_pushlstring(L, canonical.data(), canonical.size());
    lua_rawget(L, -2);
    if (!lua_isnil(L, -1)) {
        lua_remove(L, -2); // remove cache table
        return 1;
    }
    lua_pop(L, 2); // pop nil + cache table

    // Check circular dependency.
    lua_getfield(L, LUA_REGISTRYINDEX, kLoadingRegKey);
    lua_pushlstring(L, canonical.data(), canonical.size());
    lua_rawget(L, -2);
    if (!lua_isnil(L, -1)) {
        luaL_errorL(L, "circular require detected: %s", display_rel.c_str());
    }
    lua_pop(L, 1); // pop nil; keep loading table on stack
    lua_pushlstring(L, canonical.data(), canonical.size());
    lua_pushboolean(L, 1);
    lua_rawset(L, -3);
    lua_pop(L, 1); // pop loading table

    // Read file contents.
    std::ifstream in(canonical, std::ios::in | std::ios::binary);
    if (!in) {
        lua_getfield(L, LUA_REGISTRYINDEX, kLoadingRegKey);
        lua_pushlstring(L, canonical.data(), canonical.size());
        lua_pushnil(L);
        lua_rawset(L, -3);
        lua_pop(L, 1);
        luaL_errorL(L, "failed to open module: %s", display_rel.c_str());
    }
    std::ostringstream ss;
    ss << in.rdbuf();
    std::string src = ss.str();
    if (src.size() > kMaxModuleBytes) {
        lua_getfield(L, LUA_REGISTRYINDEX, kLoadingRegKey);
        lua_pushlstring(L, canonical.data(), canonical.size());
        lua_pushnil(L);
        lua_rawset(L, -3);
        lua_pop(L, 1);
        luaL_errorL(L, "module exceeds maximum size: %s", display_rel.c_str());
    }

    lua_CompileOptions opts;
    std::memset(&opts, 0, sizeof(opts));
    opts.optimizationLevel = 2;
    opts.debugLevel = 1;

    size_t bc_len = 0;
    char* bc = luau_compile(src.data(), src.size(), &opts, &bc_len);
    std::string chunk = "@" + display_rel;
    int load_rc = luau_load(L, chunk.c_str(), bc, bc_len, 0);
    std::free(bc);

    if (load_rc != 0) {
        lua_getfield(L, LUA_REGISTRYINDEX, kLoadingRegKey);
        lua_pushlstring(L, canonical.data(), canonical.size());
        lua_pushnil(L);
        lua_rawset(L, -3);
        lua_pop(L, 1);
        lua_error(L);
    }

    // Call the module chunk. Propagate runtime errors directly.
    int call_rc = lua_pcall(L, 0, 1, 0);

    // Clear loading flag.
    lua_getfield(L, LUA_REGISTRYINDEX, kLoadingRegKey);
    lua_pushlstring(L, canonical.data(), canonical.size());
    lua_pushnil(L);
    lua_rawset(L, -3);
    lua_pop(L, 1);

    if (call_rc != 0) {
        lua_error(L);
    }

    if (lua_isnil(L, -1)) {
        lua_pop(L, 1);
        lua_pushboolean(L, 1);
    }

    // Store in module cache.
    lua_getfield(L, LUA_REGISTRYINDEX, kModulesRegKey);
    lua_pushlstring(L, canonical.data(), canonical.size());
    lua_pushvalue(L, -3);
    lua_rawset(L, -3);
    lua_pop(L, 1); // pop cache table

    return 1;
}

// --- JSON -> Luau ---

class JsonParser {
public:
    JsonParser(lua_State* L, const char* data, size_t len)
        : L_(L), data_(data), len_(len), pos_(0) {}

    bool parse(std::string& err) {
        skip_ws();
        if (!parse_value(0, err)) {
            return false;
        }
        skip_ws();
        if (pos_ != len_) {
            err = "unexpected trailing characters in JSON";
            return false;
        }
        return true;
    }

private:
    lua_State* L_;
    const char* data_;
    size_t len_;
    size_t pos_;

    void skip_ws() {
        while (pos_ < len_) {
            char c = data_[pos_];
            if (c == ' ' || c == '\t' || c == '\r' || c == '\n') {
                ++pos_;
            } else {
                break;
            }
        }
    }

    bool parse_value(int depth, std::string& err) {
        if (depth > kMaxJsonDepth) {
            err = "JSON nesting depth exceeded";
            return false;
        }
        skip_ws();
        if (pos_ >= len_) {
            err = "unexpected end of JSON";
            return false;
        }
        char c = data_[pos_];
        if (c == '{') return parse_object(depth + 1, err);
        if (c == '[') return parse_array(depth + 1, err);
        if (c == '"') {
            std::string s;
            if (!parse_string(s, err)) return false;
            lua_pushlstring(L_, s.data(), s.size());
            return true;
        }
        if (c == 't') {
            if (len_ - pos_ >= 4 && std::memcmp(data_ + pos_, "true", 4) == 0) {
                pos_ += 4;
                lua_pushboolean(L_, 1);
                return true;
            }
            err = "invalid JSON literal";
            return false;
        }
        if (c == 'f') {
            if (len_ - pos_ >= 5 && std::memcmp(data_ + pos_, "false", 5) == 0) {
                pos_ += 5;
                lua_pushboolean(L_, 0);
                return true;
            }
            err = "invalid JSON literal";
            return false;
        }
        if (c == 'n') {
            if (len_ - pos_ >= 4 && std::memcmp(data_ + pos_, "null", 4) == 0) {
                pos_ += 4;
                lua_pushnil(L_);
                return true;
            }
            err = "invalid JSON literal";
            return false;
        }
        if (c == '-' || (c >= '0' && c <= '9')) {
            return parse_number(err);
        }
        err = "unexpected character in JSON";
        return false;
    }

    static bool parse_hex4(const char* p, uint32_t& out) {
        uint32_t v = 0;
        for (int i = 0; i < 4; ++i) {
            char c = p[i];
            v <<= 4;
            if (c >= '0' && c <= '9') v |= static_cast<uint32_t>(c - '0');
            else if (c >= 'a' && c <= 'f') v |= static_cast<uint32_t>(c - 'a' + 10);
            else if (c >= 'A' && c <= 'F') v |= static_cast<uint32_t>(c - 'A' + 10);
            else return false;
        }
        out = v;
        return true;
    }

    static void append_utf8(std::string& out, uint32_t cp) {
        if (cp <= 0x7F) {
            out.push_back(static_cast<char>(cp));
        } else if (cp <= 0x7FF) {
            out.push_back(static_cast<char>(0xC0 | (cp >> 6)));
            out.push_back(static_cast<char>(0x80 | (cp & 0x3F)));
        } else if (cp <= 0xFFFF) {
            out.push_back(static_cast<char>(0xE0 | (cp >> 12)));
            out.push_back(static_cast<char>(0x80 | ((cp >> 6) & 0x3F)));
            out.push_back(static_cast<char>(0x80 | (cp & 0x3F)));
        } else if (cp <= 0x10FFFF) {
            out.push_back(static_cast<char>(0xF0 | (cp >> 18)));
            out.push_back(static_cast<char>(0x80 | ((cp >> 12) & 0x3F)));
            out.push_back(static_cast<char>(0x80 | ((cp >> 6) & 0x3F)));
            out.push_back(static_cast<char>(0x80 | (cp & 0x3F)));
        }
    }

    bool parse_string(std::string& out, std::string& err) {
        if (pos_ >= len_ || data_[pos_] != '"') {
            err = "expected '\"' in JSON";
            return false;
        }
        ++pos_;
        out.clear();
        while (pos_ < len_) {
            char c = data_[pos_++];
            if (c == '"') {
                return true;
            }
            if (c == '\\') {
                if (pos_ >= len_) {
                    err = "unterminated escape in JSON string";
                    return false;
                }
                char esc = data_[pos_++];
                switch (esc) {
                    case '"': out.push_back('"'); break;
                    case '\\': out.push_back('\\'); break;
                    case '/': out.push_back('/'); break;
                    case 'b': out.push_back('\b'); break;
                    case 'f': out.push_back('\f'); break;
                    case 'n': out.push_back('\n'); break;
                    case 'r': out.push_back('\r'); break;
                    case 't': out.push_back('\t'); break;
                    case 'u': {
                        if (len_ - pos_ < 4) {
                            err = "truncated \\u escape in JSON";
                            return false;
                        }
                        uint32_t cp = 0;
                        if (!parse_hex4(data_ + pos_, cp)) {
                            err = "invalid \\u escape in JSON";
                            return false;
                        }
                        pos_ += 4;
                        if (cp >= 0xD800 && cp <= 0xDBFF) {
                            if (len_ - pos_ >= 6 && data_[pos_] == '\\' && data_[pos_ + 1] == 'u') {
                                uint32_t low = 0;
                                if (parse_hex4(data_ + pos_ + 2, low) && low >= 0xDC00 && low <= 0xDFFF) {
                                    pos_ += 6;
                                    cp = 0x10000 + (((cp - 0xD800) << 10) | (low - 0xDC00));
                                }
                            }
                        }
                        append_utf8(out, cp);
                        break;
                    }
                    default:
                        err = "invalid escape character in JSON";
                        return false;
                }
            } else {
                out.push_back(c);
            }
        }
        err = "unterminated JSON string";
        return false;
    }

    bool parse_number(std::string& err) {
        size_t start = pos_;
        if (data_[pos_] == '-') ++pos_;
        if (pos_ >= len_) {
            err = "invalid JSON number";
            return false;
        }
        if (data_[pos_] == '0') {
            ++pos_;
        } else if (data_[pos_] >= '1' && data_[pos_] <= '9') {
            while (pos_ < len_ && data_[pos_] >= '0' && data_[pos_] <= '9') ++pos_;
        } else {
            err = "invalid JSON number";
            return false;
        }
        if (pos_ < len_ && data_[pos_] == '.') {
            ++pos_;
            if (pos_ >= len_ || data_[pos_] < '0' || data_[pos_] > '9') {
                err = "invalid JSON number fraction";
                return false;
            }
            while (pos_ < len_ && data_[pos_] >= '0' && data_[pos_] <= '9') ++pos_;
        }
        if (pos_ < len_ && (data_[pos_] == 'e' || data_[pos_] == 'E')) {
            ++pos_;
            if (pos_ < len_ && (data_[pos_] == '+' || data_[pos_] == '-')) ++pos_;
            if (pos_ >= len_ || data_[pos_] < '0' || data_[pos_] > '9') {
                err = "invalid JSON number exponent";
                return false;
            }
            while (pos_ < len_ && data_[pos_] >= '0' && data_[pos_] <= '9') ++pos_;
        }
        std::string num_str(data_ + start, pos_ - start);
        char* end_ptr = nullptr;
        double val = std::strtod(num_str.c_str(), &end_ptr);
        if (end_ptr != num_str.c_str() + num_str.size()) {
            err = "failed to parse JSON number";
            return false;
        }
        lua_pushnumber(L_, val);
        return true;
    }

    bool parse_array(int depth, std::string& err) {
        ++pos_; // skip '['
        luaL_checkstack(L_, 4, "json array");
        lua_newtable(L_);
        skip_ws();
        if (pos_ < len_ && data_[pos_] == ']') {
            ++pos_;
            return true;
        }
        int idx = 1;
        while (true) {
            if (!parse_value(depth, err)) {
                lua_pop(L_, 1);
                return false;
            }
            lua_rawseti(L_, -2, idx++);
            skip_ws();
            if (pos_ >= len_) {
                lua_pop(L_, 1);
                err = "unterminated JSON array";
                return false;
            }
            if (data_[pos_] == ',') {
                ++pos_;
                continue;
            }
            if (data_[pos_] == ']') {
                ++pos_;
                return true;
            }
            lua_pop(L_, 1);
            err = "expected ',' or ']' in JSON array";
            return false;
        }
    }

    bool parse_object(int depth, std::string& err) {
        ++pos_; // skip '{'
        luaL_checkstack(L_, 4, "json object");
        lua_newtable(L_);
        skip_ws();
        if (pos_ < len_ && data_[pos_] == '}') {
            ++pos_;
            return true;
        }
        while (true) {
            skip_ws();
            std::string key;
            if (!parse_string(key, err)) {
                lua_pop(L_, 1);
                return false;
            }
            skip_ws();
            if (pos_ >= len_ || data_[pos_] != ':') {
                lua_pop(L_, 1);
                err = "expected ':' in JSON object";
                return false;
            }
            ++pos_;
            lua_pushlstring(L_, key.data(), key.size());
            if (!parse_value(depth, err)) {
                lua_pop(L_, 2);
                return false;
            }
            lua_rawset(L_, -3);
            skip_ws();
            if (pos_ >= len_) {
                lua_pop(L_, 1);
                err = "unterminated JSON object";
                return false;
            }
            if (data_[pos_] == ',') {
                ++pos_;
                continue;
            }
            if (data_[pos_] == '}') {
                ++pos_;
                return true;
            }
            lua_pop(L_, 1);
            err = "expected ',' or '}' in JSON object";
            return false;
        }
    }
};

// --- Luau -> JSON ---

void append_json_string(std::string& out, const char* s, size_t len) {
    out.push_back('"');
    for (size_t i = 0; i < len; ++i) {
        unsigned char c = static_cast<unsigned char>(s[i]);
        switch (c) {
            case '"': out.append("\\\""); break;
            case '\\': out.append("\\\\"); break;
            case '\b': out.append("\\b"); break;
            case '\f': out.append("\\f"); break;
            case '\n': out.append("\\n"); break;
            case '\r': out.append("\\r"); break;
            case '\t': out.append("\\t"); break;
            default:
                if (c < 0x20) {
                    char buf[8];
                    std::snprintf(buf, sizeof(buf), "\\u%04x", static_cast<unsigned>(c));
                    out.append(buf);
                } else {
                    out.push_back(static_cast<char>(c));
                }
                break;
        }
    }
    out.push_back('"');
}

bool luau_to_json(lua_State* L, int idx, int depth, std::string& out, std::string& err) {
    if (depth > kMaxJsonDepth) {
        err = "Luau table nesting depth exceeded";
        return false;
    }
    int abs_idx = (idx < 0 && idx > LUA_REGISTRYINDEX) ? (lua_gettop(L) + idx + 1) : idx;
    int t = lua_type(L, abs_idx);
    switch (t) {
        case LUA_TNIL:
            out.append("null");
            return true;
        case LUA_TBOOLEAN:
            out.append(lua_toboolean(L, abs_idx) ? "true" : "false");
            return true;
        case LUA_TNUMBER: {
            double n = lua_tonumber(L, abs_idx);
            if (!std::isfinite(n)) {
                out.append("null");
                return true;
            }
            if (n == std::floor(n) && n >= -9007199254740992.0 && n <= 9007199254740992.0) {
                char buf[32];
                std::snprintf(buf, sizeof(buf), "%" PRId64, static_cast<int64_t>(n));
                out.append(buf);
            } else {
                char buf[32];
                std::snprintf(buf, sizeof(buf), "%.17g", n);
                out.append(buf);
            }
            return true;
        }
        case LUA_TSTRING: {
            size_t len = 0;
            const char* s = lua_tolstring(L, abs_idx, &len);
            append_json_string(out, s, len);
            return true;
        }
        case LUA_TTABLE: {
            luaL_checkstack(L, 6, "luau_to_json");
            bool all_int_keys = true;
            size_t count = 0;
            size_t max_idx = 0;

            lua_pushnil(L);
            while (lua_next(L, abs_idx) != 0) {
                ++count;
                if (all_int_keys) {
                    if (lua_type(L, -2) == LUA_TNUMBER) {
                        double k = lua_tonumber(L, -2);
                        if (k >= 1.0 && k <= 1000000.0 && k == std::floor(k)) {
                            size_t ki = static_cast<size_t>(k);
                            if (ki > max_idx) max_idx = ki;
                        } else {
                            all_int_keys = false;
                        }
                    } else {
                        all_int_keys = false;
                    }
                }
                lua_pop(L, 1); // pop value, keep key
            }

            if (count == 0) {
                out.append("[]");
                return true;
            }

            if (all_int_keys && max_idx == count) {
                out.push_back('[');
                for (size_t i = 1; i <= count; ++i) {
                    if (i > 1) out.push_back(',');
                    lua_rawgeti(L, abs_idx, static_cast<int>(i));
                    bool ok = luau_to_json(L, -1, depth + 1, out, err);
                    lua_pop(L, 1);
                    if (!ok) return false;
                }
                out.push_back(']');
                return true;
            }

            out.push_back('{');
            bool first = true;
            lua_pushnil(L);
            while (lua_next(L, abs_idx) != 0) {
                if (lua_type(L, -2) == LUA_TSTRING) {
                    int vt = lua_type(L, -1);
                    if (vt != LUA_TFUNCTION && vt != LUA_TUSERDATA && vt != LUA_TLIGHTUSERDATA && vt != LUA_TTHREAD) {
                        if (!first) out.push_back(',');
                        first = false;
                        size_t klen = 0;
                        const char* kstr = lua_tolstring(L, -2, &klen);
                        append_json_string(out, kstr, klen);
                        out.push_back(':');
                        if (!luau_to_json(L, -1, depth + 1, out, err)) {
                            lua_pop(L, 2);
                            return false;
                        }
                    }
                }
                lua_pop(L, 1); // pop value, keep key
            }
            out.push_back('}');
            return true;
        }
        default:
            out.append("null");
            return true;
    }
}

} // namespace

extern "C" {

LuauHost* bolts_luau_new(const uint8_t* root_dir, size_t root_len) {
    auto* h = new (std::nothrow) LuauHost();
    if (!h) {
        return nullptr;
    }
    if (root_dir != nullptr && root_len > 0) {
        std::string raw(reinterpret_cast<const char*>(root_dir), root_len);
        h->root_dir = canonicalize_dir(raw);
    }

    lua_State* L = luaL_newstate();
    if (!L) {
        delete h;
        return nullptr;
    }
    h->L = L;

    luaL_openlibs(L);

    // Module cache and in-progress loading set live in the registry (unreachable from sandboxed scripts).
    lua_newtable(L);
    lua_setfield(L, LUA_REGISTRYINDEX, kModulesRegKey);
    lua_newtable(L);
    lua_setfield(L, LUA_REGISTRYINDEX, kLoadingRegKey);

    // Install sandboxed `require` before freezing globals with `luaL_sandbox`.
    lua_pushlightuserdata(L, h);
    lua_pushcclosure(L, bolts_require, "require", 1);
    lua_setglobal(L, "require");

    luaL_sandbox(L);
    luaL_sandboxthread(L);

    return h;
}

void bolts_luau_free(LuauHost* h) {
    if (!h) {
        return;
    }
    if (h->L) {
        lua_close(h->L);
        h->L = nullptr;
    }
    delete h;
}

int32_t bolts_luau_eval(
    LuauHost* h,
    const uint8_t* chunk, size_t chunk_len,
    const uint8_t* src, size_t src_len
) {
    if (!h || !h->L) {
        return 2;
    }
    h->last_err.clear();

    lua_State* L = h->L;
    std::string chunkname;
    if (chunk != nullptr && chunk_len > 0) {
        chunkname.assign(reinterpret_cast<const char*>(chunk), chunk_len);
        if (chunkname[0] != '@' && chunkname[0] != '=') {
            chunkname.insert(chunkname.begin(), '@');
        }
    } else {
        chunkname = "@config.luau";
    }

    lua_CompileOptions opts;
    std::memset(&opts, 0, sizeof(opts));
    opts.optimizationLevel = 2;
    opts.debugLevel = 1;

    size_t bc_len = 0;
    char* bc = luau_compile(
        src ? reinterpret_cast<const char*>(src) : "",
        src_len,
        &opts,
        &bc_len
    );

    lua_pushcfunction(L, bolts_err_handler, "bolts_err_handler");
    int err_idx = lua_gettop(L);

    int load_rc = luau_load(L, chunkname.c_str(), bc, bc_len, 0);
    std::free(bc);

    if (load_rc != 0) {
        size_t elen = 0;
        const char* emsg = lua_tolstring(L, -1, &elen);
        h->last_err.assign(emsg ? emsg : "syntax error", elen);
        lua_pop(L, 2); // pop error + err_handler
        return 1;
    }

    int call_rc = lua_pcall(L, 0, 0, err_idx);
    if (call_rc != 0) {
        size_t elen = 0;
        const char* emsg = lua_tolstring(L, -1, &elen);
        h->last_err.assign(emsg ? emsg : "runtime error", elen);
        lua_pop(L, 2); // pop error + err_handler
        return 2;
    }

    lua_pop(L, 1); // pop err_handler
    return 0;
}

int32_t bolts_luau_load_prelude(
    LuauHost* h,
    const uint8_t* src, size_t src_len
) {
    if (!h || !h->L) {
        return 2;
    }
    h->last_err.clear();

    lua_State* L = h->L;
    lua_CompileOptions opts;
    std::memset(&opts, 0, sizeof(opts));
    opts.optimizationLevel = 2;
    opts.debugLevel = 1;

    size_t bc_len = 0;
    char* bc = luau_compile(
        src ? reinterpret_cast<const char*>(src) : "",
        src_len,
        &opts,
        &bc_len
    );

    lua_pushcfunction(L, bolts_err_handler, "bolts_err_handler");
    int err_idx = lua_gettop(L);

    int load_rc = luau_load(L, "@prelude.luau", bc, bc_len, 0);
    std::free(bc);

    if (load_rc != 0) {
        size_t elen = 0;
        const char* emsg = lua_tolstring(L, -1, &elen);
        h->last_err.assign(emsg ? emsg : "prelude syntax error", elen);
        lua_pop(L, 2);
        return 1;
    }

    int call_rc = lua_pcall(L, 0, 1, err_idx);
    if (call_rc != 0) {
        size_t elen = 0;
        const char* emsg = lua_tolstring(L, -1, &elen);
        h->last_err.assign(emsg ? emsg : "prelude runtime error", elen);
        lua_pop(L, 2);
        return 2;
    }

    if (!lua_istable(L, -1)) {
        h->last_err = "prelude must return the bolts table";
        lua_pop(L, 2);
        return 2;
    }

    lua_getfield(L, -1, "__render");
    lua_setglobal(L, "__bolts_render");
    lua_getfield(L, -1, "__dispatch");
    lua_setglobal(L, "__bolts_dispatch");
    lua_setglobal(L, "bolts");

    lua_pop(L, 1); // pop err_handler
    return 0;
}

int32_t bolts_luau_call_json(
    LuauHost* h,
    const uint8_t* fn_name, size_t fn_len,
    const uint8_t* arg_json, size_t arg_len
) {
    if (!h || !h->L) {
        return 2;
    }
    h->last_out.clear();
    h->last_err.clear();

    lua_State* L = h->L;
    lua_pushcfunction(L, bolts_err_handler, "bolts_err_handler");
    int err_idx = lua_gettop(L);

    std::string fname(fn_name ? reinterpret_cast<const char*>(fn_name) : "", fn_len);
    lua_getglobal(L, fname.c_str());
    if (!lua_isfunction(L, -1)) {
        h->last_err = "global function not found: " + fname;
        lua_pop(L, 2); // pop non-function + err_handler
        return 2;
    }

    if (arg_json != nullptr && arg_len > 0) {
        JsonParser parser(L, reinterpret_cast<const char*>(arg_json), arg_len);
        std::string parse_err;
        if (!parser.parse(parse_err)) {
            h->last_err = "JSON decode error: " + parse_err;
            lua_pop(L, 2); // pop fn + err_handler
            return 3;
        }
    } else {
        lua_pushnil(L);
    }

    int call_rc = lua_pcall(L, 1, 1, err_idx);
    if (call_rc != 0) {
        size_t elen = 0;
        const char* emsg = lua_tolstring(L, -1, &elen);
        h->last_err.assign(emsg ? emsg : "runtime error", elen);
        lua_pop(L, 2); // pop error + err_handler
        return 2;
    }

    std::string encode_err;
    bool ok = luau_to_json(L, -1, 0, h->last_out, encode_err);
    lua_pop(L, 2); // pop result + err_handler
    if (!ok) {
        h->last_out.clear();
        h->last_err = "JSON encode error: " + encode_err;
        return 3;
    }
    return 0;
}

uint64_t bolts_luau_last_out_len(const LuauHost* h) {
    return h ? static_cast<uint64_t>(h->last_out.size()) : 0;
}

uint64_t bolts_luau_last_out_copy(const LuauHost* h, uint8_t* dst, uint64_t cap) {
    if (!h || !dst || cap == 0) {
        return 0;
    }
    size_t n = h->last_out.size();
    if (n > cap) {
        n = static_cast<size_t>(cap);
    }
    if (n > 0) {
        std::memcpy(dst, h->last_out.data(), n);
    }
    return static_cast<uint64_t>(n);
}

uint64_t bolts_luau_last_err_len(const LuauHost* h) {
    return h ? static_cast<uint64_t>(h->last_err.size()) : 0;
}

uint64_t bolts_luau_last_err_copy(const LuauHost* h, uint8_t* dst, uint64_t cap) {
    if (!h || !dst || cap == 0) {
        return 0;
    }
    size_t n = h->last_err.size();
    if (n > cap) {
        n = static_cast<size_t>(cap);
    }
    if (n > 0) {
        std::memcpy(dst, h->last_err.data(), n);
    }
    return static_cast<uint64_t>(n);
}

void bolts_luau_gc_step(LuauHost* h, int32_t kb) {
    if (!h || !h->L) {
        return;
    }
    lua_gc(h->L, LUA_GCSTEP, kb > 0 ? kb : 64);
}

} // extern "C"
