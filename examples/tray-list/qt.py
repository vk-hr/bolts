"""A tray item made with QSystemTrayIcon. Its submenu is empty until it is about to show."""

import signal

from PyQt6.QtGui import QColor, QIcon, QPixmap
from PyQt6.QtWidgets import QApplication, QMenu, QSystemTrayIcon

signal.signal(signal.SIGTERM, signal.SIG_DFL)
app = QApplication(["music"])
app.setQuitOnLastWindowClosed(False)


def icon(color):
    pixmap = QPixmap(22, 22)
    pixmap.fill(QColor(color))
    return QIcon(pixmap)


def say(*words):
    print(*words, flush=True)


menu = QMenu()
menu.addAction(icon("red"), "&Play").triggered.connect(lambda: (say("chose Play"), tray.setIcon(icon("green"))))
recent = menu.addMenu("Recent")
recent.aboutToShow.connect(lambda: recent.isEmpty() and recent.addAction("A song").triggered.connect(lambda: say("chose A song")))
menu.addSeparator()
menu.addAction("Stop").setEnabled(False)
tray = QSystemTrayIcon(icon("blue"))
tray.setToolTip("Nothing plays")
tray.setContextMenu(menu)
tray.activated.connect(lambda reason: say("activated", reason.name))
tray.show()
app.exec()
