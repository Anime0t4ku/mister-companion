"""Presentation-only layouts used by the original BlueBridge management pages."""
from PyQt6.QtCore import QEvent, QPoint, QRect, QSize, Qt
from PyQt6.QtWidgets import QBoxLayout, QGridLayout, QLayout, QSizePolicy, QTabWidget, QWidget


class ButtonFlow(QLayout):
    """Keep action buttons at their natural width and wrap at smaller sizes."""
    def __init__(self, parent=None, spacing=6):
        super().__init__(parent)
        self._items = []
        self.setContentsMargins(0, 0, 0, 0)
        self.setSpacing(spacing)

    def addItem(self, item):
        self._items.append(item)
        self.invalidate()

    def count(self):
        return len(self._items)

    def itemAt(self, index):
        return self._items[index] if 0 <= index < len(self._items) else None

    def takeAt(self, index):
        return self._items.pop(index) if 0 <= index < len(self._items) else None

    def expandingDirections(self):
        return Qt.Orientation(0)

    def hasHeightForWidth(self):
        return True

    def heightForWidth(self, width):
        return self._arrange(QRect(0, 0, width, 0), True)

    def minimumSize(self):
        size = QSize()
        for item in self._items:
            if not item.isEmpty():
                size = size.expandedTo(item.minimumSize())
        m = self.contentsMargins()
        return size + QSize(m.left() + m.right(), m.top() + m.bottom())

    def sizeHint(self):
        items = [item.sizeHint() for item in self._items if not item.isEmpty()]
        m = self.contentsMargins()
        return QSize(sum(s.width() for s in items) + max(0, len(items)-1)*self.spacing() + m.left() + m.right(),
                     max((s.height() for s in items), default=0) + m.top() + m.bottom())

    def setGeometry(self, rect):
        super().setGeometry(rect)
        self._arrange(rect, False)

    def _arrange(self, rect, measure):
        m = self.contentsMargins()
        left = rect.x() + m.left()
        right = rect.x() + rect.width() - m.right()
        x, y = left, rect.y() + m.top()
        line_height = 0
        gap = self.spacing()
        for item in self._items:
            if item.isEmpty():
                continue
            hint = item.sizeHint().expandedTo(item.minimumSize())
            width, height = hint.width(), hint.height()
            if x != left and x + width > right:
                x = left
                y += line_height + gap
                line_height = 0
            if not measure:
                item.setGeometry(QRect(QPoint(x, y), hint))
            x += width + gap
            line_height = max(line_height, height)
        return y + line_height + m.bottom() - rect.y()


class AdaptiveRow(QWidget):
    """A pair of regions that share a row on wide screens and stack on narrow ones."""
    def __init__(self, min_width=760, parent=None):
        super().__init__(parent)
        self._min_width = min_width
        self.setSizePolicy(QSizePolicy.Policy.Expanding, QSizePolicy.Policy.Preferred)
        self.box = QBoxLayout(QBoxLayout.Direction.LeftToRight, self)
        self.box.setContentsMargins(0, 0, 0, 0)
        self.box.setSpacing(10)

    def addWidget(self, widget, stretch=0):
        self.box.addWidget(widget, stretch)
        self._reflow()

    def _children(self):
        return [self.box.itemAt(i).widget() for i in range(self.box.count())
                if self.box.itemAt(i).widget() is not None
                and not self.box.itemAt(i).widget().isHidden()]

    def minimumSizeHint(self):
        children = self._children()
        if not children:
            return QSize(0, 0)
        sizes = [w.minimumSizeHint().expandedTo(w.minimumSize()) for w in children]
        return QSize(max(s.width() for s in sizes), self.box.minimumSize().height())

    def resizeEvent(self, event):
        super().resizeEvent(event)
        self._reflow()

    def showEvent(self, event):
        super().showEvent(event)
        self._reflow()

    def event(self, event):
        if event.type() == QEvent.Type.LayoutRequest and hasattr(self, 'box'):
            self._reflow()
        return super().event(event)

    def _reflow(self):
        children = self._children()
        scaled = int(self._min_width * max(1.0, self.fontMetrics().height() / 16))
        required = sum(w.minimumSizeHint().expandedTo(w.minimumSize()).width() for w in children)
        required += max(0, len(children) - 1) * self.box.spacing()
        horizontal = len(children) <= 1 or self.width() >= max(scaled, required)
        direction = QBoxLayout.Direction.LeftToRight if horizontal else QBoxLayout.Direction.TopToBottom
        if self.box.direction() != direction:
            self.box.setDirection(direction)
            self.updateGeometry()


class AdaptiveCards(QWidget):
    """Reflow persistent cards (or mapping rows) into columns without rebuilding them."""
    def __init__(self, min_card_width=340, max_columns=2, spacing=8, parent=None):
        super().__init__(parent)
        self.min_card_width = min_card_width
        self.max_columns = max_columns
        self.cards = []
        self.columns = 0
        self.grid = QGridLayout(self)
        self.grid.setContentsMargins(0, 0, 0, 0)
        self.grid.setSpacing(spacing)
        self.setSizePolicy(QSizePolicy.Policy.Expanding, QSizePolicy.Policy.Preferred)

    def add_card(self, card):
        self.cards.append(card)
        self._reflow(force=True)

    def clear_cards(self):
        for card in self.cards:
            self.grid.removeWidget(card)
            card.hide()
            card.deleteLater()
        self.cards.clear()
        self.columns = 0
        self.updateGeometry()

    def minimumSizeHint(self):
        if not self.cards:
            return QSize(0, 0)
        width = max(card.minimumSizeHint().expandedTo(card.minimumSize()).width() for card in self.cards)
        return QSize(width, self.grid.minimumSize().height())

    def resizeEvent(self, event):
        super().resizeEvent(event)
        self._reflow()

    def showEvent(self, event):
        super().showEvent(event)
        self._reflow()

    def event(self, event):
        if event.type() == QEvent.Type.LayoutRequest and hasattr(self, 'grid'):
            self._reflow()
        return super().event(event)

    def _reflow(self, force=False):
        if not self.cards:
            return
        spacing = self.grid.spacing()
        width = int(self.min_card_width * max(1.0, self.fontMetrics().height() / 16))
        width = max(width, max(card.minimumSizeHint().expandedTo(card.minimumSize()).width() for card in self.cards))
        columns = max(1, min(self.max_columns, len(self.cards), (self.width() + spacing) // (width + spacing)))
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


class ManagementPages(QTabWidget):
    """Hidden legacy tab bar, with sizing based only on the current page."""
    def __init__(self, parent=None):
        super().__init__(parent)
        self.tabBar().hide()
        self.currentChanged.connect(lambda _: self.updateGeometry())

    def minimumSizeHint(self):
        page = self.currentWidget()
        return page.minimumSizeHint().expandedTo(page.minimumSize()) if page else QSize(0, 0)

    def sizeHint(self):
        page = self.currentWidget()
        return page.sizeHint() if page else QSize(0, 0)
