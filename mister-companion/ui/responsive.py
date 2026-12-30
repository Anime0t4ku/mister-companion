"""Small reusable layout primitives for desktop and compact workspaces."""
from PyQt6.QtCore import QSize
from PyQt6.QtWidgets import QGridLayout, QStackedWidget, QWidget, QSizePolicy


class ActivePageStack(QStackedWidget):
    """Inactive workspaces must not impose their minimum size on the active page."""
    def __init__(self, parent=None):
        super().__init__(parent)
        self.currentChanged.connect(self._on_page_changed)

    def _on_page_changed(self, _index):
        self.updateGeometry()

    def minimumSizeHint(self):
        page = self.currentWidget()
        return page.minimumSizeHint().expandedTo(page.minimumSize()) if page else QSize(0, 0)

    def sizeHint(self):
        page = self.currentWidget()
        return page.sizeHint() if page else QSize(0, 0)

    def hasHeightForWidth(self):
        page = self.currentWidget()
        return bool(page and page.hasHeightForWidth())

    def heightForWidth(self, width):
        page = self.currentWidget()
        return page.heightForWidth(width) if page and page.hasHeightForWidth() else -1


class ResponsiveCardGrid(QWidget):
    """Reflow persistent widget cards without rebuilding controls or signals."""
    def __init__(self, min_card_width=320, max_columns=3, parent=None):
        super().__init__(parent)
        self.cards = []
        self.min_card_width = min_card_width
        self.max_columns = max_columns
        self.columns = 0
        self.grid = QGridLayout(self)
        self.grid.setContentsMargins(0, 0, 0, 0)
        self.grid.setSpacing(12)
        self.setSizePolicy(QSizePolicy.Policy.Expanding, QSizePolicy.Policy.Minimum)

    def add_card(self, card):
        self.cards.append(card)
        card.setParent(self)
        self._reflow(force=True)

    def minimumSizeHint(self):
        # The grid can always fall back to one column.
        hint = self.grid.minimumSize()
        return QSize(0, hint.height())

    def resizeEvent(self, event):
        super().resizeEvent(event)
        self._reflow()

    def _reflow(self, force=False):
        if not self.cards:
            return
        spacing = self.grid.spacing()
        columns = max(1, min(self.max_columns, (self.width() + spacing) // (self.min_card_width + spacing)))
        if columns == self.columns and not force:
            return
        self.columns = columns
        for card in self.cards:
            self.grid.removeWidget(card)
        for column in range(self.max_columns):
            self.grid.setColumnStretch(column, 1 if column < columns else 0)
        for index, card in enumerate(self.cards):
            self.grid.addWidget(card, index // columns, index % columns)
        self.updateGeometry()
