"""A tray item made with libayatana-appindicator. It prints what is chosen, and changes with it."""

import gi

gi.require_version("Gtk", "3.0")
gi.require_version("AyatanaAppIndicator3", "0.1")
from gi.repository import AyatanaAppIndicator3 as Indicator, Gtk

item = Indicator.Indicator.new("mail-program", "mail-read", Indicator.IndicatorCategory.COMMUNICATIONS)
item.set_status(Indicator.IndicatorStatus.ACTIVE)
item.set_title("Mail")
menu = Gtk.Menu()


def add(entry, to=menu, act=lambda e: None):
    def chosen(e):
        print("chose", e.get_label(), flush=True)
        act(e)

    entry.connect("activate", chosen)
    to.append(entry)
    entry.show()
    return entry


def arrive(_):
    check.set_label("_1 new")
    item.set_attention_icon_full("mail-unread", "new mail")
    item.set_status(Indicator.IndicatorStatus.ATTENTION)
    add(Gtk.MenuItem(label="Mark as read"))


add(Gtk.MenuItem(label="Receive"), act=arrive)
check = add(Gtk.MenuItem.new_with_mnemonic("_No new__mail"))
check.set_sensitive(False)
add(Gtk.SeparatorMenuItem())
add(Gtk.CheckMenuItem(label="Notify", active=True))
accounts = add(Gtk.MenuItem(label="Account"))
accounts.set_submenu(Gtk.Menu())
first = add(Gtk.RadioMenuItem(label="Home"), accounts.get_submenu())
add(Gtk.RadioMenuItem(label="Work", group=first), accounts.get_submenu())
first.set_active(True)
add(Gtk.MenuItem(label="Secret")).hide()
image = Gtk.ImageMenuItem(label="Quit")
image.set_image(Gtk.Image.new_from_icon_name("application-exit", Gtk.IconSize.MENU))
image.set_always_show_image(True)
add(image, act=lambda _: Gtk.main_quit())
item.set_menu(menu)
Gtk.main()
