"""Loads the Notaty extension (the parent folder) into Falkon.

QtWebEngine can run Chrome extensions, but Falkon has no way to load them or to
show their popup. This does both. Extensions loaded this way start disabled and
are forgotten when Falkon closes, so it is repeated on every start.
"""
import os

import Falkon
from PySide6 import QtCore, QtGui, QtWidgets
from PySide6.QtWebEngineCore import QWebEnginePage, QWebEngineSettings
from PySide6.QtWebEngineWidgets import QWebEngineView

HERE = os.path.dirname(os.path.realpath(__file__))
EXTENSION = os.path.dirname(HERE)


class PopupPage(QWebEnginePage):
    """Web links open in a Falkon tab, obsidian: links in Obsidian."""

    def __init__(self, profile, window, parent):
        super().__init__(profile, parent)
        self.window = window

    def acceptNavigationRequest(self, url, kind, main):
        if url.scheme() in ("chrome-extension", "blob"):
            return True
        if url.scheme() == "obsidian":
            QtGui.QDesktopServices.openUrl(url)
        return False

    def createWindow(self, kind):
        return LinkPage(self.profile(), self.window, self)


class LinkPage(QWebEnginePage):
    """Stands in for the new window a link asks for, only to learn its address."""

    def __init__(self, profile, window, parent):
        super().__init__(profile, parent)
        self.window = window

    def acceptNavigationRequest(self, url, kind, main):
        if url.scheme() in ("http", "https"):
            self.window.tabWidget().addView(url, Falkon.Qz.NT_SelectedTab)
            self.deleteLater()
        return False


class Popup(QtWidgets.QDialog):
    def __init__(self, window, url):
        super().__init__(window)
        self.setWindowTitle("Notaty")
        self.setAttribute(QtCore.Qt.WidgetAttribute.WA_DeleteOnClose)
        self.setFixedSize(410, 590)
        self.view = QWebEngineView(self)
        page = PopupPage(Falkon.MainApplication.instance().webProfile(),
                         window, self.view)
        page.settings().setAttribute(
            QWebEngineSettings.WebAttribute.JavascriptCanAccessClipboard, True)
        self.view.setPage(page)
        layout = QtWidgets.QVBoxLayout(self)
        layout.setContentsMargins(0, 0, 0, 0)
        layout.addWidget(self.view)
        page.load(url)


class Button(Falkon.AbstractButtonInterface):
    def __init__(self, plugin, window):
        super().__init__()
        self.plugin = plugin
        self.window = window
        self.popup = None
        self.setIcon(QtGui.QIcon(os.path.join(HERE, "icon.png")))
        self.setTitle("Notaty")
        self.setToolTip("Notaty highlights")
        self.clicked.connect(self.open)

    def id(self):
        return "notaty-button"

    def name(self):
        return "Notaty"

    def open(self, controller=None):
        if not self.plugin.info:
            QtWidgets.QMessageBox.warning(
                self.window, "Notaty", self.plugin.error or "Still loading.")
            return
        self.popup = Popup(self.window, self.plugin.info.actionPopupUrl())
        self.popup.show()


class NotatyPlugin(Falkon.PluginInterface, QtCore.QObject):
    def init(self, state, settingsPath):
        self.buttons = {}
        self.info = None
        self.error = ""
        app = Falkon.MainApplication.instance()
        self.manager = app.webProfile().extensionManager()
        self.manager.loadFinished.connect(self.loaded)
        self.manager.loadExtension(EXTENSION)

        plugins = app.plugins()
        plugins.mainWindowCreated.connect(self.windowCreated)
        plugins.mainWindowDeleted.connect(self.windowDeleted)
        if state == Falkon.PluginInterface.LateInitState:
            for window in app.windows():
                self.windowCreated(window)

    def loaded(self, info):
        if os.path.realpath(info.path()) != EXTENSION:
            return
        if not info.isLoaded():
            self.error = "Could not load the extension: " + info.error()
            return
        self.info = info
        self.manager.setExtensionEnabled(info, True)
        # pages opened while Falkon was starting do not have Notaty yet
        for window in Falkon.MainApplication.instance().windows():
            for tab in window.tabWidget().allTabs():
                view = tab.webView()
                if view and view.url().scheme() in ("http", "https"):
                    view.reload()

    def unload(self):
        # Anything still connected when Python shuts down crashes Falkon on exit
        plugins = Falkon.MainApplication.instance().plugins()
        plugins.mainWindowCreated.disconnect(self.windowCreated)
        plugins.mainWindowDeleted.disconnect(self.windowDeleted)
        self.manager.loadFinished.disconnect(self.loaded)
        for window in list(self.buttons):
            self.windowDeleted(window)
        if self.info and not Falkon.MainApplication.instance().isClosing():
            self.manager.unloadExtension(self.info)
        self.info = None
        self.manager = None

    def testPlugin(self):
        return True

    def windowCreated(self, window):
        b = Button(self, window)
        window.statusBar().addButton(b)
        window.navigationBar().addToolButton(b)
        self.buttons[window] = b

    def windowDeleted(self, window):
        b = self.buttons.pop(window, None)
        if b:
            b.clicked.disconnect(b.open)
            window.statusBar().removeButton(b)
            window.navigationBar().removeToolButton(b)


Falkon.registerPlugin(NotatyPlugin())
