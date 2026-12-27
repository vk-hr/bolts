// A chat program with KDE's own library, which takes an answer from the notification itself. It prints what the user
// writes, or `clicked` for a click on the notification.
#include <KNotification>
#include <KNotificationReplyAction>
#include <QGuiApplication>
#include <QTextStream>

int main(int argc, char **argv)
{
    QGuiApplication app(argc, argv);
    app.setApplicationName(QStringLiteral("reply"));
    QTextStream out(stdout);

    auto note = new KNotification(QStringLiteral("message"));
    note->setTitle(QStringLiteral("Ada"));
    note->setText(QStringLiteral("Are you coming?"));
    auto reply = std::make_unique<KNotificationReplyAction>(QStringLiteral("Reply"));
    reply->setPlaceholderText(QStringLiteral("Reply to Ada"));
    QObject::connect(reply.get(), &KNotificationReplyAction::replied, [&](const QString &text) { out << "replied " << text << Qt::endl; });
    note->setReplyAction(std::move(reply));
    QObject::connect(note->addDefaultAction(QStringLiteral("Open")), &KNotificationAction::activated, [&] { out << "clicked" << Qt::endl; });
    QObject::connect(note, &KNotification::closed, [&] { out << "closed" << Qt::endl; app.quit(); });
    note->sendEvent();
    return app.exec();
}
