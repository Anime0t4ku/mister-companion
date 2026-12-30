"""Stable navigation order and presentation-only sidebar helpers."""
from PyQt6.QtCore import Qt
from PyQt6.QtWidgets import QLabel, QSizePolicy

# Indices are kept aligned with existing page registration, including the
# Setup Notice's programmatic navigation and Remote's active-page check.
NAVIGATION_ORDER = (1, 2, 3, 0, 6, 4, 5, 7, 9, 10, 11, 12, 13, 8, 14)

class FlexibleLabel(QLabel):
    """Allow a long status/profile/path to fit without imposing a window width."""
    def __init__(self, text="", parent=None):
        super().__init__(text, parent)
        self.setSizePolicy(QSizePolicy.Policy.Ignored, QSizePolicy.Policy.Preferred)
        self.setTextInteractionFlags(Qt.TextInteractionFlag.TextSelectableByMouse)
        self.setToolTip(text)

    def setText(self, text):
        super().setText(text)
        self.setToolTip(text)
