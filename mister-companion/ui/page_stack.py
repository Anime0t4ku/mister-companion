"""Page host with scroll fallback and stable page identity.

The public methods deliberately match the subset of QTabWidget used by Companion.
Each page owns its state for the lifetime of the window; only its viewport changes.
"""
from PyQt6.QtCore import Qt
from PyQt6.QtWidgets import QFrame, QScrollArea, QStackedWidget, QWidget


class PageStack(QStackedWidget):
    def __init__(self, parent=None):
        super().__init__(parent)
        self.setObjectName("PageStack")
        self._pages = []
        self._labels = []
        self._icons = []
        self._factories = []

    def _add_page(self, page, icon, label, factory=None):
        viewport = QScrollArea()
        viewport.setObjectName("PageViewport")
        viewport.setFrameShape(QFrame.Shape.NoFrame)
        viewport.setWidgetResizable(True)
        viewport.setHorizontalScrollBarPolicy(Qt.ScrollBarPolicy.ScrollBarAsNeeded)
        viewport.setVerticalScrollBarPolicy(Qt.ScrollBarPolicy.ScrollBarAsNeeded)
        if page is not None:
            viewport.setWidget(page)
        self._pages.append(page)
        self._labels.append(label)
        self._icons.append(icon)
        self._factories.append(factory)
        return super().addWidget(viewport)

    def addTab(self, page, icon, label):
        return self._add_page(page, icon, label)

    def addLazyTab(self, factory, icon, label):
        return self._add_page(None, icon, label, factory)

    def ensure_page(self, index):
        """Construct a page without navigating to it or firing its show event."""
        if 0 <= index < len(self._pages) and self._pages[index] is None:
            factory = self._factories[index]
            if factory is not None:
                page = factory()
                self._pages[index] = page
                self._factories[index] = None
                super().widget(index).setWidget(page)
        return self.widget(index)

    def preload_page(self, index):
        page = self.ensure_page(index)
        if page is not None:
            page.ensurePolished()
            for child in page.findChildren(QWidget):
                child.ensurePolished()
            if page.layout() is not None:
                page.layout().activate()
        return page

    def setCurrentIndex(self, index):
        self.ensure_page(index)
        super().setCurrentIndex(index)

    def widget(self, index):
        return self._pages[index] if 0 <= index < len(self._pages) else None

    def currentWidget(self):
        return self.widget(self.currentIndex())

    def indexOf(self, page):
        return next((i for i, candidate in enumerate(self._pages) if candidate is page), -1)

    def setCurrentWidget(self, page):
        index = self.indexOf(page)
        if index >= 0:
            self.setCurrentIndex(index)

    def tabText(self, index):
        return self._labels[index] if 0 <= index < len(self._labels) else ""

    def setTabIcon(self, index, icon):
        if 0 <= index < len(self._icons):
            self._icons[index] = icon

    def viewport_for_page(self, page):
        index = self.indexOf(page)
        return super().widget(index) if index >= 0 else None
