import json
import time
import hashlib
from pathlib import Path
from PyQt6.QtCore import QEvent, Qt, QThread, QTimer, pyqtSignal
from PyQt6.QtGui import QColor
from PyQt6.QtWidgets import QColorDialog, QWidget, QVBoxLayout, QHBoxLayout, QLabel, QPushButton, QComboBox, QTabWidget, QFormLayout, QLineEdit, QSpinBox, QCheckBox, QScrollArea, QFileDialog, QMessageBox, QInputDialog, QDialog, QGridLayout, QGroupBox, QSizePolicy, QProgressBar, QPlainTextEdit, QFrame
from core.bluebridge import BlueBridgeService, boot_volumes, flash_volume, supports_dualsense, supports_ps3_output, OUTPUT_NAMES, PS3_OUTPUT_MODE, PS3_MANAGEMENT_WARNING, USB_MANAGEMENT_WARNING
from core.bluebridge_protocol import _uf2_info
from core.bluebridge_models import bluebridge_display_identity as bluebridge_identity, bluebridge_feature, is_bluebridge_lite
from core.bluebridge_devices import read_boot_target, same_boot_target
from core.bluebridge_releases import bluebridge_release, download_bluebridge_release, version_key
from ui.tab_header import create_tab_header
from ui.bluebridge_sections import AdaptiveCards, AdaptiveRow, ButtonFlow, ManagementPages


class BlueBridgeComboBox(QComboBox):
    """Keep wheel scrolling on the page until the options list is opened."""

    def __init__(self, parent=None):
        super().__init__(parent)
        self.setFocusPolicy(Qt.FocusPolicy.StrongFocus)

    def wheelEvent(self, event):
        # The popup's item view handles its own wheel events. On the combo
        # itself, let the nearest enclosing scroll area handle the wheel.
        event.ignore()


class BlueBridgeWorker(QThread):
    result = pyqtSignal(object)
    error = pyqtSignal(str)
    progress = pyqtSignal(int, str)

    def __init__(self, work, parent):
        super().__init__(parent)
        self.work = work

    def run(self):
        try:
            self.result.emit(self.work())
        except Exception as exc:
            self.error.emit(str(exc))


class BlueBridgeTab(QWidget):
    def __init__(self, parent):
        super().__init__(parent)
        self.main_window = parent
        self.service = None
        self.worker = None
        self.worker_quiet = False
        self.active = False
        self.ds4_forms = {}
        self.ds4_selection = None
        self.profile_data = {}
        self.profile_editor_key = None
        self.profile_editor_baseline = None
        self.profiles_data = {}
        self.controllers_data = {}
        self.blocked_devices_data = {}
        self.status_data = {}
        self.mapping = {}
        self.controls = {}
        self.macros = []
        self.installer_release = {}
        self.installer_firmware = None
        self.installer_target_key = None
        self.online_release = {}
        self.online_operation = False
        self.firmware_dialog = None
        self.firmware_directory = str(Path.home())
        self.staged_firmware = None
        self.firmware_operation = False
        self.progress_clear_timer = QTimer(self)
        self.progress_clear_timer.setSingleShot(True)
        self.progress_clear_timer.timeout.connect(self.clear_firmware_progress)
        self.tester = None
        self.capture_callback = None
        self.capture_deadline = 0
        self.closing = False
        self.deferred = []
        self.last_inventory = 0
        self.inventory_signature = []
        self.preferred_adapter = ''
        self.auto_installer = False
        self.managed_controller = None
        self.setObjectName('BlueBridgePage')
        self.setStyleSheet('''
            QWidget#BlueBridgePage QTabWidget,
            QWidget#BlueBridgePage QTabBar,
            QWidget#BlueBridgePage QScrollArea,
            QWidget#BlueBridgePage QScrollArea > QWidget,
            QWidget#BlueBridgePage QWidget#BlueBridgeSurface {
                background: transparent;
            }
            QWidget#BlueBridgePage QWidget#BlueBridgeOutputGroup,
            QWidget#BlueBridgePage QWidget#BlueBridgeOutputGroup > QLabel,
            QWidget#BlueBridgePage QLabel#BlueBridgeFixedOutput {
                background: transparent;
                border: none;
            }
            QWidget#BlueBridgePage QGroupBox#BlueBridgeCompactCard {
                padding: 5px;
            }
            QWidget#BlueBridgePage QGroupBox#BlueBridgeInlineGroup {
                border: none;
                background: transparent;
                padding: 0px;
            }
            QWidget#BlueBridgePage QGroupBox#BlueBridgeInlineGroup::title {
                left: 0px;
                padding: 0px;
            }
            QWidget#BlueBridgePage QLabel#BlueBridgeSectionTitle {
                font-weight: 700;
            }
            QWidget#BlueBridgePage QLabel#BlueBridgeHint {
                color: palette(text);
            }
            QWidget#BlueBridgePage QGroupBox::title {
                background: transparent;
            }
            QWidget#BlueBridgePage QTabWidget::pane {
                background: transparent;
                border: none;
            }
            QWidget#BlueBridgePage QWidget#BlueBridgeChooser {
                background: transparent;
            }
            QWidget#BlueBridgePage QGroupBox#BlueBridgeChoice QLabel {
                background: transparent;
            }
            QWidget#BlueBridgePage QGroupBox#BlueBridgeChoice {
                background-color: palette(alternate-base);
                border: 1px solid palette(button);
                border-radius: 12px;
                margin-top: 18px;
                padding: 14px;
                font-weight: 700;
            }
            QWidget#BlueBridgePage QGroupBox#BlueBridgeChoice::title {
                subcontrol-origin: margin;
                subcontrol-position: top left;
                left: 14px;
                padding: 0px 7px;
                color: palette(highlight);
                background: transparent;
            }
        ''')
        outer = QVBoxLayout(self)
        outer.setContentsMargins(18, 18, 18, 18)
        outer.setSpacing(8)
        header = create_tab_header(parent, 'MC BlueBridge', 'bluebridge')
        header.setSizePolicy(QSizePolicy.Policy.Expanding, QSizePolicy.Policy.Maximum)
        outer.addWidget(header)
        self.connection_bar = QWidget()
        self.connection_bar.setObjectName('BlueBridgeSurface')
        self.connection_bar.setSizePolicy(QSizePolicy.Policy.Expanding, QSizePolicy.Policy.Maximum)
        row = QHBoxLayout(self.connection_bar)
        row.setContentsMargins(0, 0, 0, 0)
        self.mode = BlueBridgeComboBox()
        self.mode.addItems(['Choose connection', 'Remote', 'USB', 'Install / Recover'])
        self.mode.setAccessibleName("Management connection")
        self.mode.setSizePolicy(QSizePolicy.Policy.Maximum, QSizePolicy.Policy.Fixed)
        row.addWidget(self.mode)
        self.adapters = BlueBridgeComboBox()
        self.adapters.setAccessibleName("BlueBridge adapter")
        self.compact_combo(self.adapters, 16)
        row.addWidget(self.adapters, 1)
        self.adapters.hide()
        row.addStretch(0)
        self.refresh_button = QPushButton('Refresh')
        self.refresh_button.setSizePolicy(QSizePolicy.Policy.Fixed, QSizePolicy.Policy.Fixed)
        row.addWidget(self.refresh_button)
        outer.addWidget(self.connection_bar)
        self.connection_bar.hide()
        self.message = QLabel('Manage an adapter through Remote or USB, or install Full on Pico 2 W or Lite on Pico W.')
        self.message.setWordWrap(True)
        self.message.setSizePolicy(QSizePolicy.Policy.Expanding, QSizePolicy.Policy.Maximum)
        self.device_indicator = QLabel()
        self.device_indicator.setWordWrap(False)
        self.device_indicator.setSizePolicy(QSizePolicy.Policy.Maximum, QSizePolicy.Policy.Preferred)
        self.device_indicator.setStyleSheet('font-weight: 700; color: palette(highlight);')
        self.device_indicator.hide()
        status_strip = AdaptiveRow(min_width=620)
        status_strip.addWidget(self.device_indicator)
        status_strip.addWidget(self.message, 1)
        outer.addWidget(status_strip)
        self.capture_cancel_button = QPushButton('Cancel Input Capture')
        self.capture_cancel_button.clicked.connect(self.cancel_capture)
        self.capture_cancel_button.hide()
        outer.addWidget(self.capture_cancel_button)
        self.chooser = AdaptiveCards(min_card_width=275, max_columns=3, spacing=12)
        self.chooser.setObjectName('BlueBridgeChooser')
        self.chooser.setSizePolicy(QSizePolicy.Policy.Expanding, QSizePolicy.Policy.Maximum)
        self.choice_buttons = []
        for mode, title, description, action in [
            (1, 'Remote', 'Manage an MC BlueBridge adapter connected to your MiSTer through Companion Remote.', 'Use Remote'),
            (2, 'USB', 'Manage an MC BlueBridge adapter connected directly to this computer.', 'Connect via USB'),
            (3, 'Install / Recover', 'Install Full on a Pico 2 W or Lite on a Pico W, or recover an adapter with a UF2 file and BOOTSEL.', 'Install / Recover'),
        ]:
            card = QGroupBox(title)
            card.setObjectName('BlueBridgeChoice')
            card_layout = QVBoxLayout(card)
            card_layout.setContentsMargins(16, 22, 16, 14)
            card_layout.setSpacing(14)
            description_label = QLabel(description)
            description_label.setWordWrap(True)
            description_label.setMinimumHeight(42)
            card_layout.addWidget(description_label)
            button = QPushButton(action)
            button.clicked.connect(lambda _, index=mode: self.mode.setCurrentIndex(index))
            card_layout.addWidget(button)
            self.choice_buttons.append(button)
            self.chooser.add_card(card)
        outer.addWidget(self.chooser, 0, Qt.AlignmentFlag.AlignTop)
        self.daemon_panel = QWidget()
        self.daemon_panel.setObjectName('BlueBridgeSurface')
        self.daemon_panel.setSizePolicy(QSizePolicy.Policy.Expanding, QSizePolicy.Policy.Maximum)
        daemon_layout = QVBoxLayout(self.daemon_panel)
        daemon_layout.setContentsMargins(0, 0, 0, 0)
        daemon_layout.setSpacing(4)
        self.daemon_status = QLabel()
        self.daemon_status.setWordWrap(True)
        daemon_layout.addWidget(self.daemon_status)
        actions, dr = self.action_bar()
        daemon_layout.addWidget(actions)
        self.daemon_buttons = []
        for title, command in [('Install / Update', 'install'), ('Start / Stop', 'start-stop'), ('Start on boot', 'toggle-boot'), ('Uninstall', 'uninstall')]:
            button = QPushButton(title)
            button.clicked.connect(lambda _, c=command: self.daemon_action(c))
            dr.addWidget(button)
            self.daemon_buttons.append(button)
        outer.addWidget(self.daemon_panel)
        self.daemon_panel.hide()
        self.pages = ManagementPages()
        outer.addWidget(self.pages, 1)
        self.build_management()
        self.build_installer(outer)
        self.pages.hide()
        self.installer.hide()
        outer.addStretch(0)
        self.mode.currentIndexChanged.connect(self.change_mode)
        self.adapters.currentIndexChanged.connect(self.select_adapter)
        self.refresh_button.clicked.connect(self.refresh)
        self.timer = QTimer(self)
        self.timer.setInterval(1500)
        self.timer.timeout.connect(self.tick)
        self.timer.start()
        self.capture_timer = QTimer(self)
        self.capture_timer.setInterval(100)
        self.capture_timer.timeout.connect(self.poll_capture)
        self.diagnostics_timer = QTimer(self)
        self.diagnostics_timer.setInterval(2000)
        self.diagnostics_timer.timeout.connect(self.poll_diagnostics)
        self.pages.currentChanged.connect(self.management_page_changed)
        self.pages.installEventFilter(self)

    def run(self, work, done=None, quiet=False):
        if self.closing:
            return
        if self.worker is not None:
            if not quiet and self.worker_quiet:
                self.defer(lambda: self.run(work, done, quiet=False))
            return
        self.worker_quiet = quiet
        if not quiet:
            self.set_busy(True)
        worker = BlueBridgeWorker(work, self)
        self.worker = worker
        started_mode = self.mode.currentIndex()
        def deliver(result):
            if not self.closing and self.mode.currentIndex() == started_mode:
                if done: done(result)
        def failed(message):
            if not self.closing and self.mode.currentIndex() == started_mode:
                self.on_error(message)
        worker.result.connect(deliver)
        worker.error.connect(failed)
        worker.progress.connect(self.show_firmware_progress)
        worker.finished.connect(self.finished)
        worker.start()

    def set_busy(self, busy):
        self.mode.setEnabled(not busy and not self.tester and not self.capture_callback)
        self.adapters.setEnabled(not busy and not self.tester and not self.capture_callback)
        self.refresh_button.setEnabled(not busy and not self.tester and not self.capture_callback)
        self.pages.setEnabled(not busy and not self.tester and not self.capture_callback)
        self.installer.setEnabled(not busy)
        for button in self.daemon_buttons:
            button.setEnabled(not busy and bool(self.main_window.connection.is_connected()))
        if self.mode.currentIndex() == 1:
            self.sync_daemon_controls()

    def defer(self, callback):
        if self.worker:
            self.deferred.append(callback)
        elif not self.closing:
            QTimer.singleShot(0, callback)

    def finished(self):
        was_quiet = self.worker_quiet
        self.worker_quiet = False
        worker = self.worker
        self.worker = None
        if worker:
            worker.deleteLater()
        if not was_quiet:
            self.set_busy(False)
        callbacks, self.deferred = self.deferred, []
        if not self.closing:
            for callback in callbacks: QTimer.singleShot(0, callback)
        if self.tester or self.capture_callback:
            self.mode.setEnabled(False)
            self.adapters.setEnabled(False)

    def on_error(self, message):
        if self.online_operation:
            self.online_operation = False
            self.latest_label.setText('Unable to complete the online update request. Please try again later.')
        if self.firmware_operation:
            self.firmware_operation = False
            self.show_firmware_progress(0, 'Failed: ' + message)
            self.clear_firmware_progress()
        self.message.setText(message)
        self.capture_cancel_button.hide()
        if self.capture_callback:
            self.capture_callback = None
            self.capture_timer.stop()
            if self.service: self.defer(lambda: self.run(lambda: self.service.api('capture/stop', {})))
        if self.tester:
            self.stop_tester()

    def button(self, row, title, callback, primary=False):
        button = QPushButton(title)
        button.clicked.connect(lambda _: callback())
        if primary:
            button.setObjectName('PrimaryAction')
        row.addWidget(button)
        return button

    def action_bar(self):
        widget = QWidget()
        widget.setObjectName('BlueBridgeSurface')
        policy = QSizePolicy(QSizePolicy.Policy.Expanding, QSizePolicy.Policy.Preferred)
        policy.setHeightForWidth(True)
        widget.setSizePolicy(policy)
        return widget, ButtonFlow(widget)

    def compact_combo(self, combo, characters=18):
        # Long option names should not force a large minimum window width.
        combo.setSizeAdjustPolicy(QComboBox.SizeAdjustPolicy.AdjustToMinimumContentsLengthWithIcon)
        combo.setMinimumContentsLength(characters)
        combo.setSizePolicy(QSizePolicy.Policy.Expanding, QSizePolicy.Policy.Fixed)
        combo.currentTextChanged.connect(lambda value, control=combo: control.setToolTip(value.strip()))
        combo.setToolTip(combo.currentText().strip())
        return combo

    def compact_card(self, title):
        card = QGroupBox(title)
        card.setObjectName('BlueBridgeCompactCard')
        return card

    def hint(self, text, full_text=None):
        label = QLabel(text)
        label.setObjectName('BlueBridgeHint')
        label.setWordWrap(True)
        if full_text:
            label.setToolTip(full_text)
        return label

    def form(self, parent=None):
        form = QFormLayout(parent) if parent is not None else QFormLayout()
        form.setRowWrapPolicy(QFormLayout.RowWrapPolicy.WrapLongRows)
        form.setFieldGrowthPolicy(QFormLayout.FieldGrowthPolicy.ExpandingFieldsGrow)
        if parent is None:
            form.setContentsMargins(0, 0, 0, 0)
        form.setSpacing(6)
        return form

    def page_header(self, layout, title, description=None):
        header = QHBoxLayout()
        label = QLabel(title)
        label.setObjectName('BlueBridgeSectionTitle')
        header.addWidget(label, 1)
        self.button(header, 'Back', lambda: self.pages.setCurrentIndex(0))
        layout.addLayout(header)
        if description:
            layout.addWidget(self.hint(description))

    def page(self, name, tabs=None, scrollable=True):
        widget = QWidget()
        widget.setObjectName('BlueBridgeSurface')
        layout = QVBoxLayout(widget)
        layout.setContentsMargins(3, 3, 3, 3)
        layout.setSpacing(8)
        section = widget
        if scrollable:
            scroll = QScrollArea()
            scroll.setFrameShape(QFrame.Shape.NoFrame)
            scroll.setWidgetResizable(True)
            scroll.setWidget(widget)
            section = scroll
        (tabs if tabs is not None else self.pages).addTab(section, name)
        return layout

    def form_control(self, form, title, key, kind='spin', low=0, high=100):
        if kind == 'check':
            control = QCheckBox()
        elif kind == 'text':
            control = QLineEdit()
        else:
            control = QSpinBox()
            control.setRange(low, high)
        self.controls[key] = control
        form.addRow(title, control)
        return control

    def build_management(self):
        overview = self.page('Overview', scrollable=False)
        adapter_status = self.compact_card('Adapter')
        adapter_status.setSizePolicy(QSizePolicy.Policy.Expanding, QSizePolicy.Policy.Maximum)
        adapter_status_layout = QVBoxLayout(adapter_status)
        adapter_status_layout.setSpacing(4)
        overview_header = AdaptiveRow(min_width=620)
        self.summary = QLabel()
        self.summary.setWordWrap(True)
        self.summary.setAlignment(Qt.AlignmentFlag.AlignLeft | Qt.AlignmentFlag.AlignVCenter)
        self.summary.setTextInteractionFlags(Qt.TextInteractionFlag.TextSelectableByMouse)
        overview_header.addWidget(self.summary, 1)
        settings = QWidget()
        settings_layout = QVBoxLayout(settings)
        settings_layout.setContentsMargins(0, 0, 0, 0)
        settings_layout.setSpacing(4)
        self.controller_mode_panel = QWidget()
        mode_layout = QVBoxLayout(self.controller_mode_panel)
        mode_layout.setContentsMargins(0, 0, 0, 0)
        mode_layout.setSpacing(4)
        self.controller_mode = BlueBridgeComboBox()
        self.controller_mode.addItem('Single controller', False)
        self.controller_mode.addItem('Multi-controller (MiSTer only)', True)
        self.controller_mode.activated.connect(self.change_controller_mode)
        mode_row = QHBoxLayout()
        mode_row.addWidget(QLabel('Controller mode'))
        mode_row.addWidget(self.compact_combo(self.controller_mode, 16), 1)
        mode_layout.addLayout(mode_row)
        note = self.hint('Multi: 2 controllers, no turbo/macros. May increase latency; changing mode restarts.',
                         'Multi mode supports up to two controllers with profiles, mappings and rumble. Turbo and macros are disabled. May increase input latency. Changing mode restarts the adapter.')
        mode_layout.addWidget(note)
        self.live_controller = BlueBridgeComboBox()
        self.live_controller.activated.connect(self.select_live_controller)
        live_row = QHBoxLayout()
        self.live_controller_label = QLabel('Active controller')
        live_row.addWidget(self.live_controller_label)
        live_row.addWidget(self.compact_combo(self.live_controller, 16), 1)
        mode_layout.addLayout(live_row)
        self.controller_mode_panel.hide()
        self.output_widget = QWidget()
        self.output_widget.setObjectName('BlueBridgeOutputGroup')
        output_row = QHBoxLayout(self.output_widget)
        output_row.setContentsMargins(0, 0, 0, 0)
        output_row.addWidget(QLabel('USB output'))
        self.output = BlueBridgeComboBox()
        output_groups = (
            ('MiSTer', ((1, 'MiSTer'),)),
            ('Computer', ((2, 'X-Input (BlueBridge)'), (7, 'X-Input (X360)'), (3, 'Generic HID'), (6, 'DualSense'))),
            ('Console', ((4, 'Nintendo Switch'), (5, 'Xbox 360'))),
        )
        def add_output_choices(combo):
            for group, outputs in output_groups:
                combo.addItem(group)
                heading = combo.model().item(combo.count() - 1)
                heading.setFlags(Qt.ItemFlag.NoItemFlags)
                font = heading.font()
                font.setBold(True)
                heading.setFont(font)
                for mode, label in outputs:
                    combo.addItem('    ' + label, mode)
        add_output_choices(self.output)
        self.dualsense_option = self.output.model().item(self.output.findData(6))
        self.dualsense_option.setEnabled(False)
        self.output.setCurrentIndex(self.output.findData(1))
        self.compact_combo(self.output, 18)
        output_row.addWidget(self.output, 1)
        settings_layout.addWidget(self.output_widget)
        self.fixed_output_label = QLabel('USB output: MiSTer')
        self.fixed_output_label.setObjectName('BlueBridgeFixedOutput')
        self.fixed_output_label.hide()
        settings_layout.addWidget(self.fixed_output_label)
        settings_layout.addWidget(self.controller_mode_panel)
        overview_header.addWidget(settings, 1)
        adapter_status_layout.addWidget(overview_header)
        overview.addWidget(adapter_status)
        self.output.activated.connect(self.change_output)
        actions, row = self.action_bar()
        self.pair_button = self.button(row, 'Start Pairing', lambda: self.command('pair', {'start': not self.status_data.get('pairing')}), primary=True)
        self.button(row, 'Paired Controllers', self.show_paired)
        self.button(row, 'Blocked Devices', self.show_blocked)
        self.disconnect_button = self.button(row, 'Disconnect', self.disconnect_controller)
        self.tester_button = self.button(row, 'Controller Tester', self.open_tester)
        self.button(row, 'Firmware', lambda: self.pages.setCurrentIndex(3))
        overview.addWidget(actions)
        self.controllers = BlueBridgeComboBox(self)
        self.controllers.hide()
        self.profile_panel = self.compact_card('Profiles')
        profile_layout = QVBoxLayout(self.profile_panel)
        profile_layout.setSpacing(6)
        self.profile_state = QLabel()
        self.profile_state.setWordWrap(True)
        profile_header = QHBoxLayout()
        profile_header.addWidget(self.profile_state, 1)
        self.close_controller_button = self.button(profile_header, 'Close Controller', self.close_managed_controller)
        self.close_controller_button.hide()
        profile_layout.addLayout(profile_header)
        self.profile_settings = AdaptiveRow(min_width=620)
        self.controller_model_group = QGroupBox('Controller Model')
        self.controller_model_group.setObjectName('BlueBridgeInlineGroup')
        model_layout = QVBoxLayout(self.controller_model_group)
        note = self.hint('Saving a different preset disconnects the controller. Turn it back on to apply.',
                         'Automatic keeps the default mapping. Select a preset to use a different controller layout. Saving a changed preset disconnects this controller. Turn it back on to apply the change.')
        model_layout.setContentsMargins(0, 0, 0, 0)
        model_layout.setSpacing(3)
        model_row = QHBoxLayout()
        self.controller_model = BlueBridgeComboBox()
        self.controller_model.addItem('Automatic', 0)
        self.controller_model.addItem('Brawler64 NSO Edition', 1)
        model_row.addWidget(self.compact_combo(self.controller_model, 16), 1)
        self.controller_model_save = self.button(model_row, 'Save model', self.save_controller_model)
        model_layout.addLayout(model_row)
        model_layout.addWidget(note)
        self.profile_settings.addWidget(self.controller_model_group, 1)
        self.controller_model_group.hide()
        self.controller_model_target = None
        self.controller_model_saved = 0

        self.output_override_group = QGroupBox('Controller USB output override')
        self.output_override_group.setObjectName('BlueBridgeInlineGroup')
        override_layout = QVBoxLayout(self.output_override_group)
        override_note = self.hint('Applies on the next connection. Only MiSTer supports multiple controllers.',
                                  'Apply this output when this controller connects. Default uses the adapter output. Only MiSTer supports multiple controllers; other overrides use this controller alone. Saving applies on the next connection.')
        override_layout.setContentsMargins(0, 0, 0, 0)
        override_layout.setSpacing(3)
        override_row = QHBoxLayout()
        self.output_override = BlueBridgeComboBox()
        self.output_override.addItem('Default (adapter output)', 0)
        add_output_choices(self.output_override)
        override_row.addWidget(self.compact_combo(self.output_override, 16), 1)
        self.button(override_row, 'Save override', self.save_output_override)
        override_layout.addLayout(override_row)
        override_layout.addWidget(override_note)
        self.profile_settings.addWidget(self.output_override_group, 1)
        profile_layout.addWidget(self.profile_settings)
        self.output_override_group.hide()
        self.profile_settings.hide()
        self.output_override_target = None
        self.output_override_saved = 0
        profile_toolbar = AdaptiveRow(min_width=600)
        picker = QWidget()
        picker_layout = QHBoxLayout(picker)
        picker_layout.setContentsMargins(0, 0, 0, 0)
        picker_layout.addWidget(QLabel('Profile'))
        self.profiles = BlueBridgeComboBox()
        picker_layout.addWidget(self.compact_combo(self.profiles, 12), 1)
        self.profiles.activated.connect(self.load_profile)
        profile_toolbar.addWidget(picker, 1)
        actions, row = self.action_bar()
        self.profile_buttons = {}
        for title in ['Create', 'Duplicate', 'Activate', 'Delete']:
            self.profile_buttons[title] = self.button(row, title, lambda t=title: self.profile_action(t))
        self.save_profile_button = self.button(row, 'Save Profile', self.save_profile, primary=True)
        profile_toolbar.addWidget(actions)
        profile_layout.addWidget(profile_toolbar)
        self.editor_tabs = QTabWidget()
        self.editor_tabs.setUsesScrollButtons(True)
        self.editor_tabs.setElideMode(Qt.TextElideMode.ElideNone)
        self.editor_tabs.setMinimumHeight(240)
        profile_layout.addWidget(self.editor_tabs, 1)
        overview.addWidget(self.profile_panel, 1)
        self.profile_panel.hide()
        overview.addStretch(0)
        mapping = self.page('Mapping', self.editor_tabs)
        actions, row = self.action_bar()
        self.button(row, 'Reset Mapping', self.reset_mapping)
        self.source_capture_button = self.button(row, 'Press Controller Button', lambda: self.capture_input(lambda i: self.mapping[i].setFocus() if i in self.mapping else None))
        mapping.addWidget(actions)
        self.mapping_grid = AdaptiveCards(min_card_width=410, max_columns=2, spacing=8)
        mapping.addWidget(self.mapping_grid)
        mapping.addStretch()
        analog = self.page('Analog', self.editor_tabs)
        self.analog_form = self.form()
        for title, key in [('Invert Left X','invert_x'),('Invert Left Y','invert_y'),('Invert Right X','invert_rx'),('Invert Right Y','invert_ry')]: self.form_control(self.analog_form, title, key, 'check')
        for title, key in [('Left stick deadzone (%)','deadzone_left'),('Right stick deadzone (%)','deadzone_right'),('Trigger deadzone (%)','trigger_deadzone')]: self.form_control(self.analog_form, title, key, high=50)
        analog.addLayout(self.analog_form)
        analog.addStretch()
        turbo = self.page('Turbo', self.editor_tabs)
        self.turbo_form = self.form()
        self.form_control(self.turbo_form, 'Enable Turbo', 'turbo_enabled', 'check')
        mode = self.compact_combo(BlueBridgeComboBox(), 18); mode.addItems(['Button shortcut (modifier + target)', 'Dedicated button - press to toggle', 'Dedicated button - hold while using Turbo']); self.controls['turbo_control_mode'] = mode; self.turbo_form.addRow('How Turbo is controlled', mode)
        self.turbo_capture_buttons = []
        for title, key in [('Shortcut modifier', 'turbo_modifier'), ('Dedicated Turbo control', 'turbo_control_button')]:
            combo = self.compact_combo(BlueBridgeComboBox(), 12); self.controls[key] = combo
            container = QWidget(); container.setObjectName('BlueBridgeSurface'); row = QHBoxLayout(container); row.setContentsMargins(0, 0, 0, 0); row.addWidget(combo, 1)
            button = self.button(row, 'Press Button', lambda c=combo: self.capture_input(lambda i: c.setCurrentIndex(c.findData(i))))
            self.turbo_capture_buttons.append(button)
            self.turbo_form.addRow(title, container)
        self.turbo_help = QLabel(); self.turbo_help.setWordWrap(True); self.turbo_form.addRow(self.turbo_help)
        self.form_control(self.turbo_form, 'Turbo rate (Hz)', 'turbo_rate_hz', low=1, high=30)
        turbo.addLayout(self.turbo_form)
        mode.currentIndexChanged.connect(self.render_turbo_help)
        self.controls['turbo_modifier'].currentIndexChanged.connect(self.render_turbo_help)
        self.turbo_buttons = QWidget(); self.turbo_buttons.setObjectName('BlueBridgeSurface'); self.turbo_checks_layout = QGridLayout(self.turbo_buttons); turbo.addWidget(self.turbo_buttons)
        turbo.addStretch()
        macros = self.page('Macros', self.editor_tabs)
        macros.addWidget(self.hint('Disabling a macro preserves its name, output buttons and assignment.'))
        self.macro_grid = AdaptiveCards(min_card_width=350, max_columns=2, spacing=10)
        macros.addWidget(self.macro_grid); macros.addStretch()
        self.ds4_pointer_tab = self.page('Touchpad & Gyro', self.editor_tabs)
        self.ds4_lightbar_tab = self.page('Lightbar', self.editor_tabs)
        self.ds4_tab_indices = (self.editor_tabs.count() - 2, self.editor_tabs.count() - 1)
        self.ds4_pointer_form = QVBoxLayout()
        self.ds4_pointer_tab.addLayout(self.ds4_pointer_form)
        self.ds4_mouse_form = QVBoxLayout()
        self.ds4_pointer_tab.addLayout(self.ds4_mouse_form)
        self.ds4_pointer_tab.addStretch()
        self.ds4_palette_form = QVBoxLayout()
        self.ds4_lightbar_tab.addLayout(self.ds4_palette_form)
        self.ds4_colour_form = QVBoxLayout()
        self.ds4_lightbar_tab.addLayout(self.ds4_colour_form)
        self.ds4_lightbar_tab.addStretch()
        self.hide_ds4_tabs()
        advanced = self.page('Advanced', self.editor_tabs)
        self.profile_name = QLineEdit(); self.profile_name.setMaxLength(23)
        form = self.form(); form.addRow('Profile name', self.profile_name); advanced.addLayout(form)
        self.profile_feature_note = QLabel(); self.profile_feature_note.setWordWrap(True); advanced.addWidget(self.profile_feature_note)
        self.identity = QLabel(); self.identity.setWordWrap(True); advanced.addWidget(self.identity)
        self.mapping_identity = self.compact_combo(BlueBridgeComboBox(), 18); advanced.addWidget(self.mapping_identity); advanced.addStretch()
        paired = self.page('Paired Controllers')
        self.page_header(paired, 'Paired Controllers', 'Manage paired controllers and stored profiles, even while offline.')
        self.controller_search = QLineEdit(); self.controller_search.setPlaceholderText('Search paired controllers'); self.controller_search.textChanged.connect(self.render_paired); paired.addWidget(self.controller_search)
        self.paired_count = QLabel(); paired.addWidget(self.paired_count)
        self.paired_rows = QVBoxLayout(); paired.addLayout(self.paired_rows); paired.addStretch()
        blocked = self.page('Blocked Devices')
        self.page_header(blocked, 'Blocked Devices', 'Devices in this list are rejected before they can pair or use a controller slot.')
        self.blocked_count = QLabel(); blocked.addWidget(self.blocked_count)
        self.blocked_rows = QVBoxLayout(); blocked.addLayout(self.blocked_rows); blocked.addStretch()
        firmware = self.page('Firmware & Configuration')
        self.page_header(firmware, 'Firmware & Configuration')
        adapter_card = self.compact_card('Adapter')
        adapter_layout = QVBoxLayout(adapter_card)
        self.firmware_label = self.hint(''); adapter_layout.addWidget(self.firmware_label)
        self.adapter_name_label = self.hint(''); adapter_layout.addWidget(self.adapter_name_label)
        actions, row = self.action_bar()
        self.adapter_rename_button = self.button(row, 'Rename Adapter', self.rename_adapter)
        self.adapter_reset_button = self.button(row, 'Reset Adapter Name', lambda: self.command('adapter/rename', {'name': ''}))
        adapter_layout.addWidget(actions)
        firmware.addWidget(adapter_card)
        update_cards = AdaptiveCards(min_card_width=350, max_columns=2, spacing=10)
        self.github_widget = self.compact_card('Online Update')
        gl = QVBoxLayout(self.github_widget)
        self.latest_label = QLabel('Check GitHub for an available firmware update.')
        self.latest_label.setWordWrap(True); gl.addWidget(self.latest_label)
        actions, row = self.action_bar()
        self.check_update_button = self.button(row, 'Check for Updates', self.check_firmware_release)
        self.check_update_button.setEnabled(False)
        self.download_button = self.button(row, 'Download & Update', lambda: self.update_firmware(True))
        self.download_button.setEnabled(False); gl.addWidget(actions); update_cards.add_card(self.github_widget)
        manual = self.compact_card('Manual Update'); manual_layout = QVBoxLayout(manual)
        manual_layout.addWidget(self.hint('Install firmware from a local MC BlueBridge UF2 file.'))
        actions, row = self.action_bar()
        self.button(row, 'Choose UF2 File', lambda: self.update_firmware(False))
        self.firmware_flash_button = self.button(row, 'Install Selected Firmware', self.install_staged_firmware)
        self.firmware_flash_button.setEnabled(False)
        manual_layout.addWidget(actions)
        self.firmware_preview = QLabel('Choose a local UF2 file to see its version before installing.'); self.firmware_preview.setWordWrap(True); manual_layout.addWidget(self.firmware_preview)
        update_cards.add_card(manual)
        firmware.addWidget(update_cards)
        options = self.compact_card('Configuration after either update')
        options_layout = QVBoxLayout(options)
        self.configuration = self.compact_combo(BlueBridgeComboBox(), 20)
        self.configuration.addItem('Preserve Configuration (recommended)', 'preserve')
        self.configuration.addItem('Reset Configuration', 'reset')
        options_layout.addWidget(self.configuration); firmware.addWidget(options)
        self.firmware_progress_label = QLabel(); self.firmware_progress_label.setWordWrap(True); self.firmware_progress_label.setSizePolicy(QSizePolicy.Policy.Expanding, QSizePolicy.Policy.Maximum); firmware.addWidget(self.firmware_progress_label)
        self.firmware_progress = QProgressBar(); self.firmware_progress.hide(); firmware.addWidget(self.firmware_progress)
        config_card = self.compact_card('Configuration')
        config_layout = QVBoxLayout(config_card)
        actions, row = self.action_bar()
        self.button(row, 'Export Configuration', self.export_config)
        self.button(row, 'Import Configuration', self.import_config)
        self.button(row, 'Reset Configuration', self.reset_config)
        config_layout.addWidget(actions)
        firmware.addWidget(config_card)
        self.diagnostics_toggle = QPushButton('Diagnostics ▸'); self.diagnostics_toggle.setCheckable(True); firmware.addWidget(self.diagnostics_toggle)
        self.diagnostics_content = self.compact_card('Connection capture'); diagnostic_layout = QVBoxLayout(self.diagnostics_content); firmware.addWidget(self.diagnostics_content); self.diagnostics_content.hide()
        diagnostic_layout.addWidget(self.hint('Capture connection history for troubleshooting. Leaving this section does not stop an active capture.'))
        actions, row = self.action_bar()
        self.diagnostics_start = self.button(row, 'Start capture', lambda: self.diagnostic_action(True))
        self.diagnostics_stop = self.button(row, 'Stop capture', lambda: self.diagnostic_action(False))
        self.diagnostics_save = self.button(row, 'Download diagnostics', self.export_diagnostics)
        diagnostic_layout.addWidget(actions)
        self.diagnostics_stop.setEnabled(False)
        self.diagnostics_status = QLabel('Capture stopped'); self.diagnostics_status.setWordWrap(True); diagnostic_layout.addWidget(self.diagnostics_status)
        details = QPushButton('Connection details'); details.setCheckable(True); diagnostic_layout.addWidget(details)
        self.diagnostics_details = QPlainTextEdit(); self.diagnostics_details.setReadOnly(True); self.diagnostics_details.setMaximumHeight(180); diagnostic_layout.addWidget(self.diagnostics_details); self.diagnostics_details.hide(); details.toggled.connect(self.diagnostics_details.setVisible)
        self.diagnostics_toggle.toggled.connect(self.toggle_diagnostics)
        actions, row = self.action_bar(); self.button(row, 'Install on Another Pico', lambda: self.mode.setCurrentIndex(3)); firmware.addWidget(actions); firmware.addStretch()

    def toggle_diagnostics(self, visible):
        self.diagnostics_content.setVisible(visible)
        self.diagnostics_toggle.setText('Diagnostics ▾' if visible else 'Diagnostics ▸')
        self.sync_diagnostics_polling()

    def management_page_changed(self, _index):
        self.sync_diagnostics_polling()
        parent = self.parentWidget()
        while parent is not None:
            if isinstance(parent, QScrollArea):
                QTimer.singleShot(0, lambda viewport=parent: viewport.verticalScrollBar().setValue(0))
                break
            parent = parent.parentWidget()

    def eventFilter(self, obj, event):
        if obj is self.pages and event.type() in (QEvent.Type.Show, QEvent.Type.Hide):
            if event.type() == QEvent.Type.Hide:
                self.diagnostics_timer.stop()
            else:
                QTimer.singleShot(0, self.sync_diagnostics_polling)
        return super().eventFilter(obj, event)

    def sync_diagnostics_polling(self):
        visible = (self.active and not self.closing and self.service
                   and self.pages.isVisible() and self.pages.currentIndex() == 3
                   and self.diagnostics_toggle.isChecked())
        if visible:
            if not self.diagnostics_timer.isActive():
                self.diagnostics_timer.start()
                self.poll_diagnostics()
        else:
            self.diagnostics_timer.stop()

    def render_diagnostics(self, result):
        data = result.get('diagnostics', {})
        active = bool(data.get('capturing'))
        self.diagnostics_start.setEnabled(not active)
        self.diagnostics_stop.setEnabled(active)
        self.diagnostics_status.setText(('Capturing' if active else 'Capture stopped') + ' · ' + str(data.get('event_count', 0)) + ' events' + (' · ' + data['error'] if data.get('error') else ''))
        self.diagnostics_details.setPlainText(json.dumps({'connections': data.get('connections', []), 'last_failure': data.get('last_failure')}, indent=2))

    def poll_diagnostics(self):
        if not self.service or not self.active or not self.pages.isVisible() or self.pages.currentIndex() != 3 or not self.diagnostics_toggle.isChecked() or self.worker or self.closing: return
        service = self.service
        adapter = service.adapter_id
        def done(result):
            if self.service is service and service.adapter_id == adapter: self.render_diagnostics(result)
        def work():
            try: return service.api('diagnostics')
            except Exception as error: return {'diagnostics': {'error': str(error)}}
        self.run(work, done, quiet=True)

    def diagnostic_action(self, start):
        if not self.service: return
        service = self.service
        self.run(lambda: service.api('diagnostics/start' if start else 'diagnostics/stop', {}), self.render_diagnostics)

    def export_diagnostics(self):
        if not self.service: return
        filename, _ = QFileDialog.getSaveFileName(self, 'Save BlueBridge diagnostics', 'BlueBridge-Diagnostics-' + time.strftime('%Y-%m-%d-%H-%M-%S') + '.json', 'JSON files (*.json)')
        if not filename: return
        service = self.service
        def work():
            report = service.api('diagnostics/report')['report']
            Path(filename).write_text(json.dumps(report, indent=2), encoding='utf-8')
            return True
        self.run(work, lambda _: self.diagnostics_status.setText('Diagnostics saved'))

    def build_installer(self, outer):
        self.installer = QWidget()
        layout = QVBoxLayout(self.installer)
        layout.setContentsMargins(0, 0, 0, 0)
        layout.setSpacing(8)
        target = self.compact_card('Install / Recover MC BlueBridge')
        target_layout = QVBoxLayout(target)
        target_layout.addWidget(self.hint('Full requires Pico 2 W (RP2350); Lite requires the original Pico W (RP2040). Hold BOOTSEL while connecting, then select the device below. Chip detection cannot verify the wireless W model; confirm the board before flashing.'))
        self.volumes = self.compact_combo(BlueBridgeComboBox(), 20)
        target_layout.addWidget(self.volumes)
        layout.addWidget(target)

        cards = AdaptiveCards(min_card_width=340, max_columns=2, spacing=10)
        manual = self.compact_card('Manual firmware')
        manual_layout = QVBoxLayout(manual)
        self.manual_path = self.hint('')
        manual_layout.addWidget(self.manual_path); self.manual_path.hide()
        actions, row = self.action_bar()
        self.button(row, 'Select MC BlueBridge UF2', self.select_uf2)
        self.install_flash_button = self.button(row, 'Flash Selected UF2', lambda: self.flash(False))
        self.install_flash_button.setEnabled(False)
        manual_layout.addWidget(actions)
        cards.add_card(manual)
        self.install_online = self.compact_card('Online firmware')
        online_layout = QVBoxLayout(self.install_online)
        self.install_latest = self.hint('Online firmware: check for a release, or select a local UF2.')
        online_layout.addWidget(self.install_latest)
        actions, row = self.action_bar()
        self.install_check_button = self.button(row, 'Check Online Release', self.check_install_release)
        self.install_check_button.setEnabled(False)
        self.install_download_button = self.button(row, 'Download & Flash', lambda: self.flash(True))
        self.install_download_button.setEnabled(False)
        online_layout.addWidget(actions)
        cards.add_card(self.install_online)
        layout.addWidget(cards)
        self.install_online.show()
        self.install_progress_label = self.hint('Select a BOOTSEL device and a matching Full or Lite UF2 file.')
        layout.addWidget(self.install_progress_label)
        self.install_progress = QProgressBar()
        self.install_progress.hide()
        layout.addWidget(self.install_progress)
        self.volumes.currentIndexChanged.connect(self.update_flash_controls)
        layout.addStretch()
        outer.addWidget(self.installer, 1)

    def change_mode(self):
        mode = self.mode.currentIndex()
        if self.worker:
            if self.worker_quiet:
                self.defer(self.change_mode)
            return

        previous_service = self.service
        self.service = None
        self.staged_firmware = None
        self.firmware_flash_button.setEnabled(False)
        self.firmware_preview.setText('Choose a local UF2 file to see its version before installing.')
        self.pages.hide()
        self.device_indicator.hide()
        self.check_update_button.setEnabled(False)
        self.installer.setVisible(mode == 3)
        self.daemon_panel.setVisible(mode == 1)
        self.adapters.clear()
        self.adapters.hide()
        self.profile_data = {}
        self.status_data = {}
        self.sync_ps3_output_options({})
        self.device_indicator.hide()
        self.reset_online_release()
        self.managed_controller = None
        self.profile_panel.hide()
        self.pages.setCurrentIndex(0)
        self.chooser.setVisible(mode == 0)
        self.connection_bar.setVisible(mode != 0)
        if mode != 3:
            self.auto_installer = False

        if mode == 2:
            service = BlueBridgeService()
            service.adapter_id = self.preferred_adapter
            self.preferred_adapter = ''
            self.service = service
            self.message.setText('Looking for MC BlueBridge USB adapters…')
            scan, render = service.adapters, self.render_adapters
        elif mode == 3:
            self.volumes.clear()
            self.volumes.addItem('Checking for Pico BOOTSEL devices…', None)
            self.update_flash_controls()
            self.message.setText('Select a BOOTSEL device and matching firmware.')
            scan, render = boot_volumes, self.render_volumes
        else:
            if previous_service:
                self.run(previous_service.close, quiet=True)
            if mode == 0:
                self.message.setText('Choose how to manage your adapter, or install Full on Pico 2 W or Lite on Pico W.')
            elif self.main_window.is_offline_mode() or not self.main_window.connection.is_connected():
                self.message.setText('Connect to a MiSTer in Online mode to use Remote. USB and Install / Recover are available without a MiSTer connection.')
            else:
                self.main_window.remote_tab.refresh_state()
                self.message.setText('Checking Companion Remote daemon…')
            return

        def work():
            if previous_service:
                previous_service.close()
            return scan()

        self.run(work, render, quiet=True)

    def daemon_action(self, command):
        remote = self.main_window.remote_tab
        if command == 'uninstall': remote.confirm_uninstall()
        else: remote.run_daemon_command(command)
        self.sync_daemon_controls()

    def sync_daemon_controls(self):
        remote = self.main_window.remote_tab
        busy = bool(remote.command_worker or remote.status_worker)
        if not busy:
            remote.update_daemon_button_state()
        sources = [remote.install_button, remote.start_stop_button, remote.boot_button, remote.uninstall_button]
        for button, source in zip(self.daemon_buttons, sources):
            button.setText(source.text())
            button.setEnabled(source.isEnabled() and not busy and self.worker is None and self.main_window.connection.is_connected())

    def sync_daemon(self):
        remote = self.main_window.remote_tab
        status = remote.last_status
        busy = bool(remote.command_worker or remote.status_worker)
        self.sync_daemon_controls()
        if not status:
            self.daemon_status.setText('Checking Companion Remote…')
            return
        installed = f'Update Available ({status.version_label} → {status.latest_version})' if status.update_available else (f'Installed ({status.version_label})' if status.installed else 'Not Installed')
        self.daemon_status.setText(f'Companion Remote · {installed} · {"Running" if status.running else "Stopped"} · Start on boot: {"Enabled" if status.startup_enabled else "Disabled"}')
        if busy: return
        if not status.ready or status.update_available:
            self.sync_ps3_output_options({})
            self.pages.hide()
            self.message.setText('Install / Update and start Companion Remote to manage MC BlueBridge remotely.')
            if self.service: self.service.close(); self.service = None
            return
        host = remote.connected_host()
        if self.service is None or self.service.host != host:
            self.service = BlueBridgeService(host)
            self.refresh()

    def tick(self):
        if not self.active or self.worker or self.closing or self.firmware_dialog: return
        mode = self.mode.currentIndex()
        if mode == 1:
            if self.main_window.is_offline_mode() or not self.main_window.connection.is_connected():
                self.sync_ps3_output_options({})
                self.pages.hide(); self.service = None; return
            self.sync_daemon()
        elif mode == 3:
            self.poll_installer()
            return
        if self.tester or self.capture_callback: return
        if self.service:
            if not self.service.adapter_id:
                self.refresh(quiet=True)
            elif time.monotonic() - self.last_inventory >= 10:
                self.last_inventory = time.monotonic()
                self.run(self.service.adapters, self.poll_inventory, quiet=True)
            else:
                service = self.service
                self.run(lambda: (service.api('status')['status'], service.api('controllers')['controllers']), self.poll_status, quiet=True)

    def poll_inventory(self, adapters):
        signature = [(a['id'], a['name']) for a in adapters]
        if signature != self.inventory_signature:
            self.render_adapters(adapters)

    def poll_status(self, result):
        status, controllers = result
        previous = self.status_data
        controllers_changed = controllers != self.controllers_data
        self.controllers_data = controllers
        changed = any(previous.get(key) != status.get(key) for key in ('connected', 'controller_connected', 'button_capabilities', 'controller', 'controller_name', 'profile', 'firmware', 'detected'))
        if status != previous or controllers_changed: self.render_status(status)
        if (changed or controllers_changed) and status.get('detected'): self.defer(self.load_all)
        elif not status.get('detected'): self.defer(self.refresh)

    def refresh(self, force=False, quiet=False):
        if self.worker:
            if self.worker_quiet and not quiet: self.defer(lambda: self.refresh(force=force))
            return
        if self.mode.currentIndex() == 1 and self.service is None:
            self.main_window.remote_tab.refresh_state(); return
        if self.mode.currentIndex() == 3:
            self.run(boot_volumes, self.render_volumes, quiet=True); return
        if not self.service: return
        self.run(self.service.adapters, self.poll_inventory if quiet else self.render_adapters, quiet=quiet)

    def render_adapters(self, adapters):
        self.inventory_signature = [(a['id'], a['name']) for a in adapters]
        current = self.service.adapter_id
        self.adapters.blockSignals(True); self.adapters.clear()
        for adapter in adapters: self.adapters.addItem(adapter['name'], adapter['id'])
        index = self.adapters.findData(current)
        self.adapters.setCurrentIndex(index if index >= 0 else 0); self.adapters.blockSignals(False)
        self.adapters.setVisible(len(adapters) > 1)
        if not adapters:
            self.sync_ps3_output_options({})
            self.pages.hide(); self.device_indicator.hide(); self.check_update_button.setEnabled(False); self.download_button.setEnabled(False); self.message.setText('No MC BlueBridge adapter detected. Connect an adapter or choose Install / Recover.')
            self.service.adapter_id = ''
            if self.main_window.is_offline_mode():
                self.auto_installer = True
                self.defer(lambda: self.mode.setCurrentIndex(3))
        else:
            self.service.adapter_id = self.adapters.currentData()
            if self.service.adapter_id != current:
                self.sync_ps3_output_options({})
                self.managed_controller = None
                self.hide_ds4_tabs()
            self.defer(self.load_all)

    def select_adapter(self):
        if not self.service: return
        if self.worker:
            if self.worker_quiet: self.defer(self.select_adapter)
            return
        self.staged_firmware = None
        self.firmware_flash_button.setEnabled(False)
        self.firmware_preview.setText('Choose a local UF2 file to see its version before installing.')
        self.service.adapter_id = self.adapters.currentData() or ''
        self.sync_ps3_output_options({})
        self.hide_ds4_tabs()
        self.reset_online_release()
        self.managed_controller = None
        self.profiles.clear()
        self.load_all()

    def load_all(self):
        if not self.service or self.worker: return
        service = self.service
        selected_index = self.profiles.currentData()
        managed = self.managed_controller
        def work():
            status = service.api('status')['status']
            controllers = service.api('controllers')['controllers']
            try: blocked = service.api('blocked-devices')['blocked_devices']
            except Exception: blocked = {'blocked_devices': []}
            profiles, profile = {}, {}
            stored = controllers.get('controllers', [])
            connected = controllers.get('connected_index', -1)
            target = managed if managed is not None else connected
            if any(c.get('index') == target for c in stored):
                profiles = service.api('profiles')['profiles']
                if profiles.get('controller_index') != target:
                    service.api('controllers/select', {'index': target})
                    status = service.api('status')['status']
                    controllers = service.api('controllers')['controllers']
                    profiles = service.api('profiles')['profiles']
                    index = profiles.get('active', 0)
                else:
                    index = selected_index
                    if index not in [p['index'] for p in profiles.get('profiles', [])]: index = profiles.get('active', 0)
                profile = service.api('profile?index=' + str(index))['profile']
            return status, controllers, blocked, profiles, profile, {}
        self.run(work, self.render_all)

    def sync_ps3_output_options(self, status):
        # Remove the row entirely on older/unknown firmware so it cannot be
        # chosen even through keyboard navigation. Both lists share the order.
        available = (bool(status.get('detected')) and supports_ps3_output(status)
                     and status.get('ps3_output_management', True))
        for combo in (self.output, self.output_override):
            index = combo.findData(PS3_OUTPUT_MODE)
            if available and index < 0:
                combo.addItem('    ' + OUTPUT_NAMES[PS3_OUTPUT_MODE], PS3_OUTPUT_MODE)
            elif not available and index >= 0:
                selected = combo.currentData() == PS3_OUTPUT_MODE
                combo.removeItem(index)
                if selected:
                    combo.setCurrentIndex(-1)

    def render_status(self, status):
        self.status_data = status
        self.sync_ps3_output_options(status)
        self.render_ds4_controls(status)
        if not status.get('detected'):
            self.pages.hide(); self.device_indicator.hide(); self.check_update_button.setEnabled(False); self.download_button.setEnabled(False); self.message.setText(status.get('message', 'Adapter disconnected')); return
        lite = is_bluebridge_lite(status)
        model = bluebridge_identity(status)
        self.device_indicator.setText('MC BlueBridge · ' + model['label'])
        self.device_indicator.show()
        self.check_update_button.setEnabled(not self.service.host or status.get('safe_firmware_updates', False))
        self.output_widget.setVisible(not lite)
        self.fixed_output_label.setVisible(lite)
        self.profile_feature_note.setText('Profiles store button remappings for this controller.' if lite else 'Profiles are output-independent. Mapping, analog, Turbo and macros stay with the profile when the global output changes.')
        connected_controller = next((c for c in self.controllers_data.get('controllers', []) if c.get('index') == self.controllers_data.get('connected_index')), None)
        connected = connected_controller is not None
        live = connected_controller.get('name', 'Controller') if connected else 'None'
        self.summary.setText(f"{status.get('adapter_name', 'MC BlueBridge adapter')} · Firmware v{status.get('firmware', '?')}\nController: {status.get('controller', status.get('controller_name', live))} · Profile: {status.get('profile', '-')}\nBattery: {str(status.get('battery_percent')) + '%' if status.get('battery_supported') else 'Unavailable'} · Bluetooth: {'Ready' if status.get('bt_ready') else 'Not ready'} · USB: {'Ready' if status.get('usb_ready') else 'Not ready'}")
        multi = bool(status.get('multi_controller'))
        self.controller_mode_panel.setVisible(bluebridge_feature(status, 'multi_controller_mode') and isinstance(status.get('multi_controller'), bool))
        self.controller_mode.setCurrentIndex(1 if status.get('multi_controller_enabled', multi) else 0)
        self.live_controller.setVisible(multi)
        self.live_controller_label.setVisible(multi)
        self.live_controller.clear()
        for controller in self.controllers_data.get('controllers', []):
            if controller.get('connected'):
                self.live_controller.addItem(controller.get('name', 'Controller'), controller['index'])
        self.live_controller.setCurrentIndex(self.live_controller.findData(self.controllers_data.get('connected_index')))
        self.live_controller.setEnabled(self.live_controller.count() > 0)
        self.output.setEnabled(not multi or bool(status.get('capabilities', {}).get('controller_output_override')))
        native = bool(status.get('capabilities', {}).get('native_xinput_modes'))
        for mode in (7,):
            option = self.output.model().item(self.output.findData(mode))
            option.setEnabled(native)
            option.setText('    ' + OUTPUT_NAMES[mode] + ('' if native else ' (requires firmware v2.0.0+)'))
        dualsense_supported = supports_dualsense(status.get('firmware'))
        self.dualsense_option.setEnabled(dualsense_supported)
        self.dualsense_option.setText('    DualSense' + ('' if dualsense_supported else ' (requires firmware v1.1.0+)'))
        for index, feature in ((1, 'profile_tuning'), (2, 'turbo'), (3, 'macros')):
            visible = bluebridge_feature(status, feature) and (index == 1 or not multi)
            if not visible and self.editor_tabs.currentIndex() == index: self.editor_tabs.setCurrentIndex(0)
            self.editor_tabs.setTabVisible(index, visible)
        count = sum(bool(c.get('connected')) for c in self.controllers_data.get('controllers', []))
        self.pair_button.setVisible((count < 4 or status.get('pairing')) if multi else not connected)
        self.pair_button.setText('Stop Pairing' if status.get('pairing') else 'Start Pairing')
        occupied = sum(bool(c.get('connected')) for c in self.controllers_data.get('controllers', []))
        self.pair_button.setEnabled(bool(status.get('pairing')) or occupied < int(status.get('max_connected', 1)))
        self.disconnect_button.setVisible(connected)
        self.tester_button.setVisible(connected)
        index = self.output.findData(int(status.get('output_mode', 1)))
        self.output.setCurrentIndex(index if index >= 0 else self.output.findData(1))
        self.mapping_identity.setVisible(not multi and int(status.get('output_mode', 1)) == 1)
        self.adapter_name_label.setText(status.get('adapter_name', 'MC BlueBridge adapter'))
        naming = status.get('capabilities', {}).get('adapter_rename', False)
        self.adapter_rename_button.setEnabled(bool(naming))
        self.adapter_reset_button.setEnabled(bool(naming and status.get('adapter_custom_name')))
        self.firmware_label.setText(f"Installed firmware: v{status.get('firmware', '?')} · Configuration schema: {status.get('config_schema', '?')}")

    def render_all(self, result):
        status, controllers, blocked, profiles, profile, release = result
        editor_key = (status.get('edition'), self.service.host, self.service.adapter_id, profiles.get('controller_index'), profile.get('id', profile.get('index')))
        preserve_editor = bool(profile) and self.profile_editor_baseline is not None and editor_key == self.profile_editor_key and self.profile_editor_state() != self.profile_editor_baseline
        self.controllers_data = controllers; self.blocked_devices_data = blocked; self.profiles_data = profiles; self.render_status(status)
        self.controllers.clear()
        for controller in controllers.get('controllers', []): self.controllers.addItem(controller.get('name', 'Controller') + (' · Connected' if controller.get('connected') else ' · Offline'), controller['index'])
        self.controllers.setCurrentIndex(self.controllers.findData(profiles.get('controller_index')))
        self.profiles.clear()
        for item in profiles.get('profiles', []): self.profiles.addItem(item['name'], item['index'])
        self.profiles.setCurrentIndex(self.profiles.findData(profile.get('index')))
        if not preserve_editor: self.render_profile(profile)
        self.profile_panel.setVisible(bool(profile))
        selected = next((c for c in controllers.get('controllers', []) if c.get('index') == profiles.get('controller_index')), {})
        self.profile_panel.setTitle(selected.get('name', 'Controller') + ' Profiles')
        self.render_output_override(selected)
        self.render_controller_model(selected)
        self.profile_settings.setVisible(not self.controller_model_group.isHidden() or not self.output_override_group.isHidden())
        self.profile_state.setText('Connected controller' if selected.get('connected') else 'Paired · Offline — stored settings remain editable')
        self.close_controller_button.setVisible(bool(profile) and self.managed_controller is not None and not selected.get('connected'))
        self.profile_buttons['Activate'].setVisible(bool(selected.get('connected')))
        self.profile_buttons['Delete'].setEnabled(profile.get('index', 0) != 0)
        self.render_paired()
        self.github_widget.show()
        if self.online_release.get('available'):
            self.render_firmware_release(self.online_release)
        self.pages.setVisible(bool(status.get('detected')))
        self.sync_diagnostics_polling()
        self.message.setText('MC BlueBridge connected via ' + ('Remote' if self.service.host else 'USB'))

    def render_controller_model(self, controller):
        available = (bluebridge_feature(self.status_data, 'controller_model_override')
                     and bool(controller) and controller.get('model_override_available') is True
                     and (not getattr(self.service, 'host', '') or self.status_data.get('controller_model_management') is True))
        self.controller_model_group.setVisible(available)
        if not available:
            self.controller_model_target = None
            return
        target = (self.service, self.service.adapter_id, controller['index'], controller['id'])
        saved = int(controller.get('model_override', 0))
        automatic = 'Xbox Controller' if controller.get('automatic_kind') == 32 else 'Generic Gamepad'
        self.controller_model.setItemText(0, 'Automatic (' + automatic + ')')
        if target != self.controller_model_target or self.controller_model.currentData() == self.controller_model_saved:
            self.controller_model.setCurrentIndex(self.controller_model.findData(saved))
        self.controller_model_target, self.controller_model_saved = target, saved

    def save_controller_model(self, target=None, model=None):
        target = target or self.controller_model_target
        if model is None:
            model = self.controller_model.currentData()
        if not target or target != self.controller_model_target or model is None:
            return
        if self.worker:
            if self.worker_quiet:
                self.defer(lambda: self.save_controller_model(target, model))
            return
        service, adapter_id, index, controller_id = target
        def save():
            if self.service is not service or service.adapter_id != adapter_id:
                raise RuntimeError('Selected adapter changed. Reopen the controller settings.')
            return service.api('controllers/model', {'index': index, 'id': controller_id, 'model': model})
        def saved(result):
            if self.controller_model_target == target:
                self.controller_model_saved = model
            requested = result.get('settings', {}).get('disconnect_requested', False)
            self.message.setText('Controller model saved. Disconnecting the controller; turn it back on to apply the layout.' if requested else 'Controller model saved. It will apply on the next controller connection.')
            self.defer(self.load_all)
        self.run(save, saved)

    def render_output_override(self, controller):
        supported = bluebridge_feature(self.status_data, 'controller_output_override')
        self.output_override_group.setVisible(supported and bool(controller))
        if not supported or not controller:
            self.output_override_target = None
            return
        target = (self.service, self.service.adapter_id, controller['index'], controller['id'])
        saved = int(controller.get('output_override', 0))
        if target != self.output_override_target or self.output_override.currentData() == self.output_override_saved:
            self.output_override.setCurrentIndex(self.output_override.findData(saved))
        self.output_override_target, self.output_override_saved = target, saved
        for mode in OUTPUT_NAMES:
            source_index = self.output.findData(mode)
            option_index = self.output_override.findData(mode)
            if source_index < 0 or option_index < 0:
                continue
            source = self.output.model().item(source_index)
            option = self.output_override.model().item(option_index)
            option.setEnabled(source.isEnabled())
            option.setText(source.text())

    def save_output_override(self):
        target = self.output_override_target
        mode = self.output_override.currentData()
        if not target or mode is None:
            return
        if self.worker:
            if self.worker_quiet:
                self.defer(self.save_output_override)
            return
        if mode in (5, 7, PS3_OUTPUT_MODE):
            warning = PS3_MANAGEMENT_WARNING if mode == PS3_OUTPUT_MODE else USB_MANAGEMENT_WARNING
            if not self.confirm('This override applies on the next controller connection. ' + warning):
                return
        service, adapter_id, index, controller_id = target
        def save():
            if self.service is not service or service.adapter_id != adapter_id:
                raise RuntimeError('Selected adapter changed. Reopen the controller settings.')
            return service.api('controllers/output', {'index': index, 'id': controller_id, 'mode': mode})
        def saved(_):
            if self.output_override_target == target:
                self.output_override_saved = mode
            self.message.setText('Controller output override saved. It applies when the controller reconnects.')
            self.defer(self.load_all)
        self.run(save, saved)

    def selected_ds4(self):
        index = self.managed_controller
        if index is None:
            index = self.controllers_data.get('connected_index')
        return next((controller for controller in self.controllers_data.get('controllers', [])
                     if controller['index'] == index and controller.get('kind') == 4), None)

    def ds4_controller_colour(self, controller):
        if controller:
            return next((choice for choice in (self.status_data.get('lightbar') or {}).get('controllers', [])
                         if (choice['index'], choice['id']) == (controller['index'], controller['id'])), None)

    def hide_ds4_tabs(self):
        if self.editor_tabs.currentIndex() in self.ds4_tab_indices:
            self.editor_tabs.setCurrentIndex(0)
        for index in self.ds4_tab_indices:
            self.editor_tabs.setTabVisible(index, False)
        self.ds4_selection = None

    def render_ds4_controls(self, status):
        controller = self.selected_ds4()
        if not self.service or not status.get('detected') or not controller:
            self.hide_ds4_tabs()
            return

        selection = (self.service, self.service.adapter_id, controller['index'], controller['id'])
        if selection != self.ds4_selection:
            self.ds4_selection = selection
            self.ds4_forms.clear()
        caps = status.get('capabilities', {})
        pointer = bool(caps.get('touch_mouse'))
        lightbar = bool(caps.get('ds4_lightbar'))
        for index, visible in zip(self.ds4_tab_indices, (pointer, lightbar)):
            if not visible and self.editor_tabs.currentIndex() == index:
                self.editor_tabs.setCurrentIndex(0)
            self.editor_tabs.setTabVisible(index, visible)

        mouse, aim = status.get('touch_mouse'), status.get('ds4_aim')
        self.render_ds4_form('touch-mouse', self.ds4_pointer_form,
                             (mouse, aim) if mouse and (aim or not caps.get('ds4_gyro')) else None,
                             self.build_ds4_pointer)
        right_click = status.get('ds4_mouse')
        if caps.get('ds4_right_click'):
            self.render_ds4_form('ds4-mouse', self.ds4_mouse_form,
                                 (right_click['right_click'],) if right_click is not None else None,
                                 self.build_ds4_mouse)
        else:
            self.clear_layout(self.ds4_mouse_form)
            self.ds4_forms.pop('ds4-mouse', None)
        palette = status.get('lightbar') or {}
        self.render_ds4_form('lightbar/palette', self.ds4_palette_form,
                             (palette['theme'], palette['players']) if palette else None,
                             self.build_ds4_palette)
        colour = self.ds4_controller_colour(controller)
        colour_data = (controller['name'], bool(controller.get('connected')), colour['player'],
                       colour['custom_enabled'], colour['rgb']) if colour else None
        self.render_ds4_form('lightbar/controller', self.ds4_colour_form, colour_data,
                             self.build_ds4_controller)

    def render_ds4_form(self, route, layout, data, build):
        previous = self.ds4_forms.get(route)
        if previous:
            previous_data, payload, baseline = previous
            if data == previous_data or (data is not None and payload and payload() != baseline):
                return
        self.clear_layout(layout)
        if data is None:
            message = QLabel('Settings are unavailable. Refresh the adapter and try again.')
            message.setWordWrap(True)
            layout.addWidget(message)
            self.ds4_forms[route] = (None, None, None)
            return
        group = QGroupBox({
            'touch-mouse': 'Pointer settings',
            'ds4-mouse': 'Touchpad click',
            'lightbar/palette': 'Adapter palette',
            'lightbar/controller': 'Controller colour',
        }[route])
        form = self.form(group)
        payload = build(form, *data)
        target = self.ds4_selection
        save = QPushButton('Save settings')
        save.clicked.connect(lambda: self.save_ds4_settings(target, route, payload()))
        form.addRow(save)
        layout.addWidget(group)
        self.ds4_forms[route] = (data, payload, payload())

    def ds4_choice(self, form, label, items, selected):
        combo = self.compact_combo(BlueBridgeComboBox(), 14)
        for text, value in items:
            combo.addItem(text, value)
        combo.setCurrentIndex(combo.findData(selected))
        form.addRow(label, combo)
        return combo

    def ds4_check(self, form, label, checked):
        control = QCheckBox(label)
        control.setChecked(bool(checked))
        form.addRow(control)
        return control

    def build_ds4_mouse(self, form, right_click):
        enabled = self.ds4_check(form, 'Enable right-click on the right half of the touchpad', right_click)
        note = QLabel('Off: the whole touchpad clicks left. On: left half clicks left; right half clicks right. A held click keeps its button until release. Mouse output must also be enabled. Saving does not restart the adapter.')
        note.setWordWrap(True)
        form.addRow(note)
        return lambda: {'right_click': enabled.isChecked()}

    def build_ds4_pointer(self, form, mouse, aim):
        note = QLabel('These settings apply to the adapter. Mouse output requires single-controller MiSTer mode. Applying changes restarts the adapter.')
        note.setWordWrap(True)
        form.addRow(note)
        enabled = self.ds4_check(form, 'Use the touchpad as a USB mouse', mouse['enabled'])
        if aim:
            gyro = self.ds4_check(form, 'Enable gyro mouse (experimental)', aim['enabled'])
            sensitivity = QSpinBox()
            sensitivity.setRange(1, 200)
            sensitivity.setSuffix('%')
            sensitivity.setValue(aim['sensitivity'])
            form.addRow('Sensitivity', sensitivity)
            activation = self.ds4_choice(form, 'Move the pointer', [
                ('Whenever gyro is enabled', 0), ('While touching the touchpad', 1),
                ('While holding L2', 2),
            ], aim['activation'])
            labels = ('Cross', 'Circle', 'Square', 'Triangle', 'L1', 'R1', 'L2', 'R2',
                      'Share', 'Options', 'L3', 'R3', 'PS', 'Touchpad click')
            pause = self.ds4_choice(form, 'Hold to pause and recenter', [('None', 255), *[(label, index) for index, label in enumerate(labels)]], aim['pause_button'])
            flags = [
                self.ds4_check(form, label, aim['flags'] & (1 << bit))
                for bit, label in enumerate(('Invert horizontal movement', 'Invert vertical movement', 'Use R2 for mouse click'))
            ]
            gyro_note = QLabel('Enable USB mouse output to use gyro. Hold the pause button with the controller still for at least half a second to zero drift. R2 mouse click replaces gamepad R2.')
            gyro_note.setWordWrap(True)
            form.addRow(gyro_note)

        def payload():
            settings = {'enabled': enabled.isChecked()}
            if aim:
                settings['ds4_aim'] = {
                    'enabled': gyro.isChecked(),
                    'sensitivity': sensitivity.value(),
                    'activation': activation.currentData(),
                    'pause_button': pause.currentData(),
                    'flags': sum(1 << bit for bit, control in enumerate(flags) if control.isChecked()),
                }
            return settings

        return payload

    def ds4_colour_button(self, form, label, rgb, on_pick=None):
        button = QPushButton()

        def set_colour(channels):
            button.setText(QColor(*channels).name().upper())

        def read_colour():
            colour = QColor(button.text())
            return [colour.red(), colour.green(), colour.blue()]

        def pick():
            colour = QColorDialog.getColor(QColor(button.text()), button, label)
            if colour.isValid():
                set_colour((colour.red(), colour.green(), colour.blue()))
                if on_pick:
                    on_pick()

        set_colour(rgb)
        button.clicked.connect(pick)
        form.addRow(label, button)
        return button, set_colour, read_colour

    def build_ds4_palette(self, form, theme_id, players):
        theme = self.ds4_choice(form, 'Color theme', [('Custom', 0), ('Sega', 1), ('Nintendo', 2)], theme_id)
        presets = {1: ((0, 0, 64), (64, 32, 0)), 2: ((64, 0, 0), (0, 64, 0))}

        def select_custom():
            theme.setCurrentIndex(theme.findData(0))

        colours = [
            self.ds4_colour_button(form, f'Player {index} color', rgb, select_custom if index <= 2 else None)
            for index, rgb in enumerate(players, 1)
        ]

        def apply_theme():
            for (_, set_colour, _), rgb in zip(colours, presets.get(theme.currentData(), ())):
                set_colour(rgb)

        theme.activated.connect(apply_theme)

        def payload():
            return {'theme': theme.currentData(), 'players': [read_colour() for _, _, read_colour in colours]}

        return payload

    def build_ds4_controller(self, form, controller_name, connected, player_id, custom_enabled, rgb):
        _, _, index, controller_id = self.ds4_selection
        name = QLabel(controller_name + ('' if connected else ' · Offline'))
        name.setTextFormat(Qt.TextFormat.PlainText)
        form.addRow('Controller', name)
        player = self.ds4_choice(form, 'Player color', [('Automatic (BlueBridge slot)', 0),
                                 *[(f'Player {index}', index) for index in range(1, 5)]], player_id)
        custom = self.ds4_check(form, 'Override with a custom color', custom_enabled)
        button, _, read_colour = self.ds4_colour_button(form, 'Custom color', rgb)

        def update_enabled():
            button.setEnabled(custom.isChecked())
            player.setEnabled(not custom.isChecked())

        custom.toggled.connect(update_enabled)
        update_enabled()

        def payload():
            return {'index': index, 'id': controller_id, 'player': player.currentData(),
                    'custom_enabled': custom.isChecked(), 'rgb': read_colour()}

        return payload

    def save_ds4_settings(self, target, route, settings):
        if self.worker:
            if self.worker_quiet:
                self.defer(lambda: self.save_ds4_settings(target, route, settings))
            return
        if target != self.ds4_selection:
            return
        service, adapter_id, _, _ = target

        def save():
            if self.service is not service or service.adapter_id != adapter_id:
                raise RuntimeError('Selected BlueBridge adapter changed. Reopen DualShock 4 settings.')
            result = service.api(route, settings)
            if not result.get('mouse', {}).get('restart_required'):
                return True
            deadline = time.monotonic() + 12
            while time.monotonic() < deadline:
                time.sleep(0.75)
                try:
                    if any(adapter['id'] == adapter_id for adapter in service.adapters()):
                        status = service.api('status')['status']
                        mouse = status.get('touch_mouse') or {}
                        aim = status.get('ds4_aim') or {}
                        if mouse.get('active') != settings['enabled']:
                            continue
                        requested_aim = settings.get('ds4_aim', {})
                        if all(aim.get(key) == value for key, value in requested_aim.items()) and not aim.get('restart_required'):
                            return True
                except Exception:
                    pass
            return False

        def saved(reconnected):
            if target == self.ds4_selection:
                self.ds4_forms.pop(route, None)
            if reconnected:
                self.defer(self.load_all)
            else:
                self.pages.hide()
                self.message.setText('Settings saved. Refresh to check whether the adapter has restarted.')

        self.run(save, saved)

    def load_profile(self):
        index = self.profiles.currentData()
        if index is not None:
            self.run(lambda: self.service.api('profile?index=' + str(index))['profile'], self.render_profile)

    def labels(self):
        return self.profiles_data.get('labels', ['Button ' + str(i + 1) for i in range(26)])

    def physical_buttons(self):
        mask = int(self.profiles_data.get('capabilities', {}).get('buttons', 67108863))
        if self.status_data.get('controller_connected', self.status_data.get('connected', False)) and self.profiles_data.get('controller_index') == self.controllers_data.get('connected_index') and self.status_data.get('button_capabilities'): mask &= int(self.status_data['button_capabilities'])
        return [(i, name) for i, name in enumerate(self.labels()) if mask & (1 << i)]

    def clear_layout(self, layout):
        while layout.count():
            item = layout.takeAt(0)
            if item.widget(): item.widget().deleteLater()
            elif item.layout(): self.clear_layout(item.layout())

    def button_choices(self, combo, selected=255):
        combo.clear(); combo.addItem('None', 255)
        for i, name in self.physical_buttons(): combo.addItem(name, i)
        combo.setCurrentIndex(max(0, combo.findData(selected)))

    def output_checks(self, layout, mask):
        checks = []
        for i, name in enumerate(self.labels()[:16]):
            check = QCheckBox(name); check.setChecked(bool(mask & (1 << i))); layout.addWidget(check, i // 4, i % 4); checks.append(check)
        return checks

    def render_profile(self, profile):
        self.profile_data = profile
        self.profile_name.setText(profile.get('name', ''))
        self.profile_buttons['Delete'].setEnabled(profile.get('index', 0) != 0)
        self.mapping_grid.clear_cards()
        self.mapping = {}
        physical = self.physical_buttons()
        for i, name in physical:
            mapping_row = QWidget()
            mapping_row.setObjectName('BlueBridgeSurface')
            row = QHBoxLayout(mapping_row)
            row.setContentsMargins(0, 0, 0, 0)
            source = QLabel(name)
            source.setWordWrap(True)
            source.setMinimumWidth(min(self.fontMetrics().horizontalAdvance('M' * 13), max(
                (self.fontMetrics().horizontalAdvance(label) for _, label in physical), default=0) + 10))
            source.setSizePolicy(QSizePolicy.Policy.Minimum, QSizePolicy.Policy.Preferred)
            row.addWidget(source)
            combo = self.compact_combo(BlueBridgeComboBox(), 12)
            combo.setAccessibleName(f'{name} mapping')
            for j, label in enumerate(self.labels()[:16]): combo.addItem(label, j)
            if not self.status_data.get('multi_controller') and bluebridge_feature(self.status_data, 'macros'):
                for j in range(4):
                    macro = (profile.get('macros', []) + [{}] * 4)[j]
                    combo.addItem((macro.get('name') or 'Unnamed macro') + ('' if macro.get('enabled') else ' (disabled)'), 16 + j)
            if not self.status_data.get('multi_controller') and bluebridge_feature(self.status_data, 'turbo'):
                combo.addItem('Turbo control', 21 if profile.get('turbo_control_mode') == 2 else 20)
            elif not is_bluebridge_lite(self.status_data) and self.status_data.get('multi_controller') and i < len(profile.get('map', [])) and 16 <= profile['map'][i] <= 21:
                combo.addItem('Saved special mapping (inactive in multi mode)', profile['map'][i])
            combo.addItem('Disabled', 22)
            values = profile.get('map', [])
            combo.setCurrentIndex(combo.findData(values[i]) if i < len(values) and combo.findData(values[i]) >= 0 else combo.findData(22))
            self.mapping[i] = combo; row.addWidget(combo, 1)
            combo.activated.connect(self.sync_macro_from_mapping)
            button = self.button(row, 'Press Button', lambda c=combo: self.capture_input(lambda n: self.capture_destination(c, n)))
            button.setVisible(self.is_selected_live())
            self.mapping_grid.add_card(mapping_row)
        caps = self.profiles_data.get('capabilities', {})
        for key, control in self.controls.items():
            value = profile.get(key, False if isinstance(control, QCheckBox) else 0)
            if isinstance(control, QCheckBox): control.setChecked(bool(value))
            elif isinstance(control, QSpinBox): control.setValue(int(value))
            elif key == 'turbo_control_mode': control.setCurrentIndex(int(value))
            elif isinstance(control, QComboBox): self.button_choices(control, int(value))
        for key, capability in [('invert_x','left_stick'),('invert_y','left_stick'),('invert_rx','right_stick'),('invert_ry','right_stick'),('deadzone_left','left_stick'),('deadzone_right','right_stick')]: self.analog_form.setRowVisible(self.controls[key], caps.get(capability, True))
        self.analog_form.setRowVisible(self.controls['trigger_deadzone'], caps.get('left_trigger', True) or caps.get('right_trigger', True))
        self.source_capture_button.setVisible(self.is_selected_live())
        for button in self.turbo_capture_buttons: button.setVisible(self.is_selected_live())
        self.render_turbo_help()
        self.clear_layout(self.turbo_checks_layout)
        self.turbo_checks = self.output_checks(self.turbo_checks_layout, int(profile.get('turbo_mask', 0)))
        self.macro_grid.clear_cards(); self.macros = []
        for m in range(4):
            macro = (profile.get('macros', []) + [{}] * 4)[m]
            card = self.compact_card('Macro ' + str(m + 1))
            form = self.form(card); name = QLineEdit(macro.get('name', '')); name.setMaxLength(15); enabled = QCheckBox(); enabled.setChecked(bool(macro.get('enabled')))
            form.addRow('Name', name); form.addRow('Enabled', enabled)
            assign = self.compact_combo(BlueBridgeComboBox(), 12); assignment = next((i for i, v in enumerate(profile.get('map', [])) if v == 16 + m), 255); self.button_choices(assign, assignment); form.addRow('Activation button', assign)
            row = QHBoxLayout(); button = self.button(row, 'Press Button', lambda c=assign: self.capture_input(lambda i: self.assign_macro_capture(c, i))); button.setVisible(self.is_selected_live()); form.addRow(row)
            macro_state = QLabel('Not assigned' if assignment == 255 else 'Activated by ' + self.labels()[assignment]); form.addRow(macro_state)
            assign.currentIndexChanged.connect(lambda _, c=assign, label=macro_state: label.setText('Not assigned' if c.currentData() == 255 else 'Activated by ' + c.currentText()))
            grid = QGridLayout(); checks = self.output_checks(grid, int(macro.get('output_mask', 0))); form.addRow(grid)
            self.macro_grid.add_card(card); self.macros.append((name, enabled, assign, checks, assignment))
            assign.activated.connect(lambda _, slot=m: self.sync_macro_assignment(slot))
            name.textChanged.connect(self.refresh_mapping_options)
            enabled.toggled.connect(self.refresh_mapping_options)
        controller = next((c for c in self.controllers_data.get('controllers', []) if c['index'] == self.profiles_data.get('controller_index')), {})
        identity = f"Controller: {controller.get('name', '-')}\nBluetooth ID: {controller.get('bluetooth_id', '-')}\nNative VID: 0x{int(controller.get('native_vid', 0)):04X} · Native PID: 0x{int(controller.get('native_pid', 0)):04X}"
        if not self.status_data.get('multi_controller') and int(self.status_data.get('output_mode', 1)) == 1: identity += f"\nMiSTer virtual PID: 0x{int(profile.get('mister_identity', 0)):04X}"
        self.identity.setText(identity)
        self.mapping_identity.clear(); self.mapping_identity.addItem('Separate MiSTer mapping', -1)
        for item in self.profiles_data.get('profiles', []):
            if item['index'] != profile.get('index'): self.mapping_identity.addItem('Share with ' + item['name'], item['index'])
        self.mapping_identity.setCurrentIndex(max(0, self.mapping_identity.findData(profile.get('shared_with', -1) if profile.get('mapping_mode') == 'shared' else -1)))
        self.render_identity()
        self.refresh_mapping_options()
        self.profile_editor_key = (self.status_data.get('edition'), self.service.host, self.service.adapter_id, self.profiles_data.get('controller_index'), profile.get('id', profile.get('index')))
        self.profile_editor_baseline = self.profile_editor_state()

    def is_selected_live(self):
        return any(c.get('connected') and c.get('index') == self.profiles_data.get('controller_index') for c in self.controllers_data.get('controllers', []))

    def show_blocked(self):
        if not self.status_data.get('capabilities', {}).get('device_blacklist'):
            self.message.setText('Blocked device management requires newer BlueBridge firmware.')
            return
        if not self.service: return
        service = self.service
        def done(result):
            self.blocked_devices_data = result.get('blocked_devices', {})
            self.render_blocked()
            self.pages.setCurrentIndex(2)
        self.run(lambda: service.api('blocked-devices'), done)

    def render_blocked(self):
        while self.blocked_rows.count():
            item = self.blocked_rows.takeAt(0)
            if item.widget(): item.widget().deleteLater()
            elif item.layout():
                while item.layout().count():
                    child = item.layout().takeAt(0)
                    if child.widget(): child.widget().deleteLater()
        devices = self.blocked_devices_data.get('blocked_devices', []) if isinstance(self.blocked_devices_data, dict) else []
        self.blocked_count.setText(str(len(devices)) + ' blocked device' + ('' if len(devices) == 1 else 's'))
        if not devices:
            self.blocked_rows.addWidget(QLabel('No Bluetooth devices are blocked.'))
            return
        for device in devices:
            card = self.compact_card(device.get('name') or 'Bluetooth Device')
            row = QHBoxLayout(card)
            row.addWidget(self.hint('Bluetooth ID: ' + device.get('id', '-')), 1)
            self.button(row, 'Unblock', lambda d=device: self.unblock_device(d))
            self.blocked_rows.addWidget(card)

    def block_controller(self, controller):
        device_id = controller.get('bluetooth_id', '')
        if not device_id: return
        if not self.confirm('Block ' + controller.get('name', 'this device') + '? It will be forgotten as a controller and prevented from pairing or connecting until you unblock it.'): return
        service = self.service
        def done(_):
            self.managed_controller = None
            self.message.setText('Device blocked. Its blacklist entry will remain even if controller records are removed.')
            self.defer(self.load_all)
        self.run(lambda: service.api('blocked-devices/block', {'id': device_id, 'name': controller.get('name', 'Bluetooth Device')}), done)

    def unblock_device(self, device):
        if not self.confirm('Unblock ' + (device.get('name') or device.get('id', 'this device')) + '? It will be allowed to pair again.'): return
        service = self.service
        def done(_): self.defer(self.show_blocked)
        self.run(lambda: service.api('blocked-devices/unblock', {'id': device.get('id', '')}), done)

    def show_paired(self):
        self.managed_controller = None
        self.pages.setCurrentIndex(1)
        self.render_paired()
        self.defer(self.load_all)

    def render_paired(self):
        self.clear_layout(self.paired_rows)
        query = self.controller_search.text().lower()
        controllers = [c for c in self.controllers_data.get('controllers', []) if query in c.get('name', '').lower() or query in c.get('bluetooth_id', '').lower()]
        self.paired_count.setText(str(len(controllers)) + ' paired controller' + ('' if len(controllers) == 1 else 's'))
        naming = self.status_data.get('capabilities', {}).get('controller_rename', False)
        if not controllers:
            self.paired_rows.addWidget(self.hint('No controllers match your search.' if query else 'No paired controllers yet. Start pairing from Overview.'))
        for controller in controllers:
            index = controller['index']
            card = self.compact_card(controller.get('name', 'Controller'))
            layout = QVBoxLayout(card)
            layout.setSpacing(6)
            count = controller.get('profiles', 0)
            layout.addWidget(self.hint(('Connected' if controller.get('connected') else 'Offline') + ' · ' + str(count) + ' profile' + ('' if count == 1 else 's') + ' · Bluetooth ID: ' + controller.get('bluetooth_id', '-')))
            actions, row = self.action_bar()
            self.button(row, 'Manage', lambda i=index: self.manage_controller(i), primary=True)
            rename = self.button(row, 'Rename', lambda i=index: self.rename_controller(i)); rename.setEnabled(bool(naming))
            reset = self.button(row, 'Reset Name', lambda i=index: self.command('controllers/rename', {'index': i, 'name': ''})); reset.setEnabled(bool(naming and controller.get('custom_name')))
            block = self.button(row, 'Block', lambda c=controller: self.block_controller(c)); block.setEnabled(bool(controller.get('bluetooth_id')) and bool(self.status_data.get('capabilities', {}).get('device_blacklist')))
            self.button(row, 'Forget', lambda i=index: self.forget_controller(i))
            layout.addWidget(actions)
            self.paired_rows.addWidget(card)

    def manage_controller(self, index):
        controller = next((c for c in self.controllers_data.get('controllers', []) if c.get('index') == index), None)
        if not controller: return
        self.managed_controller = index if self.status_data.get('multi_controller') or not controller.get('connected') else None
        self.profiles.clear()
        self.profile_data = {}
        self.pages.setCurrentIndex(0)
        self.hide_ds4_tabs()
        self.command('controllers/select', {'index': index})

    def close_managed_controller(self):
        if self.worker:
            self.defer(self.close_managed_controller)
            return
        index = self.managed_controller
        if index is None or index == self.controllers_data.get('connected_index'):
            return
        self.managed_controller = None
        self.profiles.clear()
        self.profile_data = {}
        self.profile_panel.hide()
        self.close_controller_button.hide()
        self.render_ds4_controls(self.status_data)
        self.load_all()

    def disconnect_controller(self):
        if not self.confirm('Disconnect this controller? Pairing and profiles will be preserved.'): return
        self.managed_controller = None
        self.profile_panel.hide()
        self.command('controllers/disconnect', {})

    def select_live_controller(self):
        index = self.live_controller.currentData()
        if index is not None: self.manage_controller(index)

    def change_controller_mode(self):
        enabled = bool(self.controller_mode.currentData())
        if not self.confirm('Change controller mode? The adapter will restart and connected controllers will disconnect. Saved profiles are preserved.'):
            self.controller_mode.setCurrentIndex(1 if self.status_data.get('multi_controller_enabled', self.status_data.get('multi_controller')) else 0)
            return
        self.capture_callback = None
        self.capture_timer.stop()
        self.capture_cancel_button.hide()
        self.managed_controller = None
        self.profile_editor_baseline = None
        self.profiles.clear()
        service = self.service
        self.run(lambda: service.api('mode', {'multi_controller': enabled}), lambda _: self.defer(self.load_all))

    def change_output(self):
        mode = self.output.currentData()
        previous = int(self.status_data.get('output_mode', 1) or 1)
        if mode is None or mode == previous:
            return
        if mode == 6 and not self.confirm('DualSense presents your paired controller as a wired DualSense for compatible computer games and apps. PS5 console support is unavailable. Continue?'):
            self.output.setCurrentIndex(self.output.findData(previous))
            return
        if mode in (5, 7, PS3_OUTPUT_MODE):
            warning = PS3_MANAGEMENT_WARNING if mode == PS3_OUTPUT_MODE else USB_MANAGEMENT_WARNING
            if not self.confirm(warning):
                index = self.output.findData(previous)
                if index >= 0: self.output.setCurrentIndex(index)
                return
        def done(_):
            self.status_data['output_mode'] = mode
            self.mapping_identity.setVisible(mode == 1)
            self.render_identity()
            if mode == PS3_OUTPUT_MODE:
                self.message.setText('PS3 output selected. USB management is unavailable in this mode. Hold BOOTSEL for 5 seconds to return to MiSTer; overrides are preserved.')
            elif mode in (5, 7):
                self.message.setText('Output changed. USB management may disconnect. Hold BOOTSEL for 5 seconds to disconnect controllers and return to MiSTer; overrides are preserved.')
            else:
                self.message.setText('Output changed. Profile settings are preserved.')
        self.run(lambda: self.service.api('output', {'mode': mode}), done)

    def render_turbo_help(self, *args):
        mode = self.controls['turbo_control_mode'].currentIndex()
        for key, visible in [('turbo_modifier', mode == 0), ('turbo_control_button', mode != 0)]:
            self.turbo_form.setRowVisible(self.controls[key].parentWidget(), visible)
        self.turbo_help.setVisible(mode == 0)
        self.turbo_help.setText(self.controls['turbo_modifier'].currentText() + ' + a controller button toggles Turbo for that button. The shortcut is consumed and is not sent to the output.')
        self.refresh_mapping_options()

    def refresh_mapping_options(self, *args):
        turbo = 21 if self.controls['turbo_control_mode'].currentIndex() == 2 else 20
        if self.status_data.get('multi_controller') or is_bluebridge_lite(self.status_data): return
        for combo in self.mapping.values():
            for m, (name, enabled, _, _, _) in enumerate(self.macros):
                i = combo.findData(16 + m)
                if i >= 0: combo.setItemText(i, (name.text() or 'Unnamed macro') + ('' if enabled.isChecked() else ' (disabled)'))
            old = combo.findData(20)
            if old < 0: old = combo.findData(21)
            if old >= 0: combo.setItemData(old, turbo)

    def capture_destination(self, combo, button):
        if button >= 16:
            self.message.setText('That extended input cannot be used as a direct output.')
            return
        combo.setCurrentIndex(combo.findData(button))
        self.sync_macro_from_mapping()

    def sync_macro_from_mapping(self, *args):
        for m, (_, _, assign, _, _) in enumerate(self.macros):
            source = next((i for i, combo in self.mapping.items() if combo.currentData() == 16 + m), 255)
            assign.blockSignals(True); assign.setCurrentIndex(assign.findData(source)); assign.blockSignals(False)

    def sync_macro_assignment(self, slot):
        source = self.macros[slot][2].currentData()
        for i, combo in self.mapping.items():
            if combo.currentData() == 16 + slot: combo.setCurrentIndex(combo.findData(i if i < 16 else 22))
        if source in self.mapping:
            self.mapping[source].setCurrentIndex(self.mapping[source].findData(16 + slot))
        self.sync_macro_from_mapping()

    def assign_macro_capture(self, combo, button):
        combo.setCurrentIndex(combo.findData(button))
        slot = next((i for i, macro in enumerate(self.macros) if macro[2] is combo), None)
        if slot is not None: self.sync_macro_assignment(slot)

    def render_identity(self):
        controller = next((c for c in self.controllers_data.get('controllers', []) if c.get('index') == self.profiles_data.get('controller_index')), {})
        identity = 'Controller: ' + controller.get('name', '-')
        identity += '\nBluetooth ID: ' + controller.get('bluetooth_id', '-')
        identity += f"\nNative VID: 0x{int(controller.get('native_vid', 0)):04X} · Native PID: 0x{int(controller.get('native_pid', 0)):04X}"
        if not self.status_data.get('multi_controller') and int(self.status_data.get('output_mode', 1)) == 1: identity += f"\nMiSTer virtual PID: 0x{int(self.profile_data.get('mister_identity', 0)):04X}"
        self.identity.setText(identity)

    def cancel_capture(self):
        self.capture_callback = None
        self.capture_timer.stop()
        self.capture_cancel_button.hide()
        if self.service: self.defer(lambda: self.run(lambda: self.service.api('capture/stop', {})))
        self.message.setText('Input capture cancelled.')

    def command(self, path, payload):
        self.run(lambda: self.service.api(path, payload), lambda _: self.defer(self.load_all))

    def ask_name(self, title, value='', limit=23):
        name, ok = QInputDialog.getText(self, title, 'Name:', text=value)
        if not ok: return None
        if len(name.encode('utf-8')) > limit or any(c in name for c in '|\r\n'):
            self.message.setText(f'Name must be at most {limit} bytes and contain no | or line breaks.'); return None
        return name

    def rename_adapter(self):
        if not self.status_data.get('capabilities', {}).get('adapter_rename'): self.message.setText('Update firmware to rename adapters.'); return
        name = self.ask_name('Rename Adapter', self.status_data.get('adapter_custom_name', ''), 31)
        if name is not None: self.command('adapter/rename', {'name': name})

    def rename_controller(self, index=None):
        if not self.status_data.get('capabilities', {}).get('controller_rename'): self.message.setText('Update firmware to rename controllers.'); return
        if index is None: index = self.controllers.currentData()
        controller = next((c for c in self.controllers_data.get('controllers', []) if c.get('index') == index), {})
        name = self.ask_name('Rename Controller', controller.get('custom_name') or controller.get('name', ''), limit=31)
        if name is not None: self.command('controllers/rename', {'index': index, 'name': name})

    def confirm(self, message):
        return QMessageBox.question(self, 'MC BlueBridge', message) == QMessageBox.StandardButton.Yes

    def forget_controller(self, index=None):
        if index is None: index = self.controllers.currentData()
        if self.confirm('Forget this controller and delete its profiles?'):
            if self.managed_controller == index: self.managed_controller = None
            self.command('controllers/forget', {'index': index})

    def profile_action(self, action):
        index = self.profiles.currentData()
        if action == 'Delete':
            if index == 0: self.message.setText('The default profile cannot be deleted.'); return
            if not self.confirm('Delete this profile?'): return
        if action == 'Activate' and self.profiles_data.get('controller_index') != self.controllers_data.get('connected_index'):
            self.message.setText('Connect this controller before activating its profile.'); return
        payload = {'index': index}
        if action in ('Create','Duplicate','Rename'):
            name = self.ask_name(action + ' Profile', self.profiles.currentText() + (' Copy' if action == 'Duplicate' else '') if action != 'Create' else '')
            if name is None: return
            import re
            if not re.fullmatch(r'[A-Za-z0-9 _.-]{1,23}', name): self.message.setText('Use 1–23 letters, numbers, spaces, underscores, dots or hyphens.'); return
            payload['name'] = name
        self.command('profiles/' + ('select' if action == 'Activate' else action.lower()), payload)

    def reset_mapping(self):
        for i, combo in self.mapping.items(): combo.setCurrentIndex(max(0, combo.findData(i if i < 16 else 22)))
        self.sync_macro_from_mapping()

    def profile_editor_state(self):
        if not self.profile_data: return None
        mapping = list(self.profile_data.get('map', []))
        for i, combo in self.mapping.items(): mapping[i] = combo.currentData()
        macros = []
        for m, (name, enabled, assign, checks, previous) in enumerate(self.macros):
            if not self.status_data.get('multi_controller') and assign.currentData() != previous:
                for i, value in enumerate(mapping):
                    if value == 16 + m: mapping[i] = i if i < 16 else 22
                if assign.currentData() != 255: mapping[assign.currentData()] = 16 + m
            macros.append({'macro': m, 'name': name.text(), 'enabled': enabled.isChecked(), 'output_mask': sum(1 << i for i, c in enumerate(checks) if c.isChecked())})
        tuning = {'turbo_mask': sum(1 << i for i, c in enumerate(self.turbo_checks) if c.isChecked())}
        for key, control in self.controls.items():
            tuning[key] = control.isChecked() if isinstance(control, QCheckBox) else control.value() if isinstance(control, QSpinBox) else control.currentIndex() if key == 'turbo_control_mode' else control.currentData()
        return {'name': self.profile_name.text().strip(), 'map': mapping, 'macros': macros, 'tuning': tuning, 'identity': self.mapping_identity.currentData()}

    def save_profile(self):
        if not self.profile_data: return
        index = self.profile_data['index']
        new_name = self.profile_name.text().strip()
        import re
        if not re.fullmatch(r'[A-Za-z0-9 _.-]{1,23}', new_name):
            self.message.setText('Use 1–23 letters, numbers, spaces, underscores, dots or hyphens for the profile name.')
            return
        identity_target = self.mapping_identity.currentData()
        multi = bool(self.status_data.get('multi_controller'))
        mister_mode = not multi and self.status_data.get('output_mode', 1) == 1
        draft = self.profile_editor_state()
        mapping = draft['map']
        tuning = dict(draft['tuning'], profile=index)
        macros = [dict(macro, profile=index) for macro in draft['macros']]
        allow_tuning = bluebridge_feature(self.status_data, 'profile_tuning')
        allow_macros = bluebridge_feature(self.status_data, 'macros')
        service = self.service
        old_name = self.profile_data.get('name')
        old_mapping = list(self.profile_data['map'])
        def work():
            if new_name != old_name: service.api('profiles/rename', {'index': index, 'name': new_name})
            for i, value in enumerate(mapping):
                if value != old_mapping[i]: service.api('profile/map', {'profile': index, 'input': i, 'output': value})
            if allow_tuning: service.api('profile/tuning', tuning)
            if not multi and allow_macros:
                for macro in macros: service.api('profile/macro', macro)
            if mister_mode:
                service.api('profile/mister-mapping', {'profile': index, 'mode': 'share' if identity_target >= 0 else 'separate', 'target': identity_target})
        def saved(_):
            self.profile_editor_baseline = None
            self.defer(self.load_all)
        self.run(work, saved)

    def save_identity(self):
        target = self.mapping_identity.currentData()
        self.command('profile/mister-mapping', {'profile': self.profile_data['index'], 'mode': 'share' if target >= 0 else 'separate', 'target': target})

    def capture_input(self, callback):
        if self.profiles_data.get('controller_index') != self.controllers_data.get('connected_index'): self.message.setText('Connect this controller to capture input.'); return
        self.capture_callback = callback
        self.capture_cancel_button.show()
        self.capture_deadline = time.monotonic() + 10
        self.run(lambda: self.service.api('capture/start', {'mode': 'ONCE'}), lambda _: self.capture_timer.start())
        self.message.setText('Press a controller button…')

    def open_tester(self):
        connected = self.controllers_data.get('connected_index', -1)
        if connected < 0: return
        self.managed_controller = None
        def work():
            self.service.api('controllers/select', {'index': connected})
            profiles = self.service.api('profiles')['profiles']
            self.service.api('capture/start', {'mode': 'TESTER'})
            return profiles
        self.run(work, self.show_tester)

    def show_tester(self, profiles):
        self.profiles_data = profiles
        dialog = QDialog(self); dialog.setWindowTitle('MC BlueBridge Controller Tester'); dialog.resize(650, 450)
        layout = QVBoxLayout(dialog); layout.addWidget(QLabel('Controller input is captured while the tester is open.'))
        self.tester_view = BlueBridgeComboBox(); self.tester_view.addItem('Raw Input', 'raw')
        if self.status_data.get('capabilities', {}).get('remapped_tester'): self.tester_view.addItem('Remapped Output', 'output')
        layout.addWidget(self.tester_view)
        self.test_buttons = QLabel(); self.test_buttons.setWordWrap(True); layout.addWidget(self.test_buttons)
        self.test_axes = QLabel(); self.test_axes.setWordWrap(True); layout.addWidget(self.test_axes)
        row = QHBoxLayout(); self.rumble_strength = BlueBridgeComboBox()
        for percent, strength in [(25,64),(50,128),(75,192),(100,255)]: self.rumble_strength.addItem(str(percent) + '%', strength)
        self.rumble_strength.setCurrentIndex(1)
        row.addWidget(self.rumble_strength)
        self.rumble_button = self.button(row, 'Test Rumble', self.test_rumble)
        layout.addLayout(row); close = QPushButton('Close'); close.clicked.connect(dialog.close); layout.addWidget(close)
        dialog.finished.connect(self.stop_tester); self.tester = dialog
        self.mode.setEnabled(False); self.adapters.setEnabled(False)
        dialog.show(); self.capture_timer.start()

    def test_rumble(self):
        strength = self.rumble_strength.currentData()
        self.run(lambda: self.service.api('rumble', {'strength': strength, 'duration': 500}))

    def poll_capture(self):
        if self.worker or not self.service: return
        self.run(lambda: self.service.api('capture/status')['capture'], self.render_capture, quiet=True)

    def render_capture(self, capture):
        if self.capture_callback:
            button = capture.get('button', capture.get('input', capture.get('source', -1)))
            if capture.get('ready') and button is not None and 0 <= int(button) < len(self.labels()):
                callback = self.capture_callback; self.capture_callback = None; self.capture_cancel_button.hide(); callback(int(button)); self.capture_timer.stop()
                self.defer(lambda: self.run(lambda: self.service.api('capture/stop', {})))
            elif time.monotonic() > self.capture_deadline:
                self.capture_callback = None; self.capture_cancel_button.hide(); self.capture_timer.stop(); self.defer(lambda: self.run(lambda: self.service.api('capture/stop', {})))
                self.message.setText('Input capture timed out.')
            return
        if not self.tester: return
        if not capture.get('mode'):
            self.tester.close(); return
        output = self.tester_view.currentData() == 'output'
        data = capture.get('output', {}) if output else capture
        buttons = int(data.get('buttons', 0))
        labels = list(enumerate(self.labels()[:16])) if output else self.physical_buttons()
        self.test_buttons.setText('\n'.join(('● ' if buttons & (1 << i) else '○ ') + name for i, name in labels))
        caps = {'dpad':True,'left_stick':True,'right_stick':True,'left_trigger':True,'right_trigger':True} if output else self.profiles_data.get('capabilities', {})
        rows = []
        hat = int(data.get('hat', 0))
        dpad = ([0,1,9,8,10,2,6,4,5][hat] if 0 <= hat <= 8 else 0) if output else int(data.get('dpad', 0))
        if caps.get('dpad'): rows.append('D-pad: ' + (' + '.join(label for mask, label in [(1,'Up'),(2,'Down'),(4,'Left'),(8,'Right')] if dpad & mask) or 'Neutral'))
        if caps.get('left_stick'): rows.append(f"Left stick: X {data.get('x',0)} / Y {data.get('y',0)}")
        if caps.get('right_stick'): rows.append(f"Right stick: X {data.get('rx',0)} / Y {data.get('ry',0)}")
        for key, cap, title in [('lt','left_trigger','Left trigger'),('rt','right_trigger','Right trigger')]:
            if caps.get(cap): rows.append(title + ': ' + str(data.get(key, 0)))
        rows.append('Battery: ' + (str(capture.get('battery_percent', 0)) + '%' if capture.get('battery_supported') else 'Unavailable'))
        self.test_axes.setText('\n'.join(rows)); self.rumble_button.setEnabled(bool(capture.get('rumble_supported')))

    def stop_tester(self):
        self.capture_timer.stop()
        dialog = self.tester; self.tester = None
        if dialog: dialog.deleteLater()
        if self.service and not self.closing:
            self.defer(lambda: self.run(lambda: self.service.api('capture/stop', {}), lambda _: self.defer(self.load_all)))

    def choose_firmware_file(self, selected):
        if self.firmware_dialog or self.closing: return
        dialog = QFileDialog(self, 'Select MC BlueBridge Firmware', self.firmware_directory, 'UF2 Firmware (*.uf2)')
        dialog.setFileMode(QFileDialog.FileMode.ExistingFile)
        dialog.setAcceptMode(QFileDialog.AcceptMode.AcceptOpen)
        dialog.setWindowModality(Qt.WindowModality.WindowModal)
        self.firmware_dialog = dialog
        timer_running = self.timer.isActive()
        self.timer.stop()
        def finished(result):
            paths = dialog.selectedFiles() if result == QDialog.DialogCode.Accepted else []
            self.firmware_dialog = None
            dialog.deleteLater()
            if timer_running and not self.closing: self.timer.start()
            if paths and not self.closing:
                self.firmware_directory = str(Path(paths[0]).parent)
                selected(paths[0])
        dialog.finished.connect(finished)
        dialog.open()

    def reset_online_release(self):
        self.online_release = {}
        self.latest_label.setText('Check GitHub for an available firmware update.')
        self.download_button.setEnabled(False)

    def check_firmware_release(self):
        if self.service and self.service.host and not self.status_data.get('safe_firmware_updates', False):
            self.message.setText('Update Companion Remote to ' + ('v4.6.0' if is_bluebridge_lite(self.status_data) else 'v4.5.0') + ' before installing BlueBridge firmware.'); return
        if not self.service: return
        self.latest_label.setText('Checking for updates…')
        self.download_button.setEnabled(False)
        self.online_operation = True
        self.run(lambda: self.service.api('firmware/releases?force=1'), lambda result: self.render_firmware_release(result.get('release', {})))

    def render_firmware_release(self, release):
        self.online_operation = False
        self.online_release = release
        current = self.status_data.get('firmware', '')
        newer = bool(release.get('available') and current and version_key(release['version']) > version_key(current))
        self.download_button.setEnabled(newer and bool(self.status_data.get('detected')) and (not self.service.host or self.status_data.get('safe_firmware_updates', False)) and release.get('edition', 'full') == bluebridge_identity(self.status_data)['edition'])
        if release.get('available'):
            self.latest_label.setText(('Update available: v' if newer else 'Up to date. Latest available firmware: v') + release['version'])
        else:
            self.latest_label.setText(release.get('message', 'Online firmware is not available yet. You can install a local UF2 file below.'))

    def update_firmware(self, online):
        if self.service and self.service.host and not self.status_data.get('safe_firmware_updates', False):
            self.message.setText('Update Companion Remote to ' + ('v4.6.0' if is_bluebridge_lite(self.status_data) else 'v4.5.0') + ' before installing BlueBridge firmware.'); return
        if online:
            if not self.online_release.get('available'): return
            self.staged_firmware = None
            self.firmware_flash_button.setEnabled(False)
            self.firmware_preview.setText('Choose a local UF2 file to see its version before installing.')
            self.online_operation = True
            self.latest_label.setText('Downloading and validating firmware…')
            def downloaded(result):
                self.online_operation = False
                info = result['firmware']
                self.staged_firmware = info
                self.render_firmware_release(self.online_release)
                self.defer(self.install_staged_firmware)
            self.run(lambda: self.service.api('firmware/download', {}), downloaded)
            return
        def selected(path):
            self.staged_firmware = None
            self.firmware_flash_button.setEnabled(False)
            self.firmware_preview.setText('Validating selected firmware…')
            self.message.setText('Validating selected firmware…')
            self.run(lambda: self.service.api('firmware/inspect', data=Path(path).read_bytes()), self.confirm_firmware)
        self.choose_firmware_file(selected)

    def confirm_firmware(self, result):
        self.staged_firmware = result['firmware']
        info = self.staged_firmware
        warning = ' Same installed version.' if info.get('relation') == 'same' else ' Older than the installed version.' if info.get('relation') == 'older' else ''
        self.firmware_preview.setText(f"Ready to flash v{info['version']} over v{info['current_version']}.{warning}")
        self.firmware_flash_button.setEnabled(True)
        self.message.setText('Firmware validated. Click Install Selected Firmware to install it.')

    def clear_firmware_progress(self):
        self.firmware_progress.hide()
        self.install_progress.hide()

    def show_firmware_progress(self, percent, message):
        self.progress_clear_timer.stop()
        recovery = self.mode.currentIndex() == 3
        bar = self.install_progress if recovery else self.firmware_progress
        label = self.install_progress_label if recovery else self.firmware_progress_label
        label.setText(message)
        bar.show()
        bar.setRange(0, 0 if percent < 0 else 100)
        if percent >= 0: bar.setValue(percent)
        self.message.setText(message)

    def firmware_report(self, percent, message):
        if self.worker: self.worker.progress.emit(percent, message)

    def install_staged_firmware(self):
        if self.service and self.service.host and not self.status_data.get('safe_firmware_updates', False):
            self.message.setText('Update Companion Remote to ' + ('v4.6.0' if is_bluebridge_lite(self.status_data) else 'v4.5.0') + ' before installing BlueBridge firmware.'); return
        if not self.staged_firmware: return
        info = self.staged_firmware
        configuration = self.configuration.currentData()
        warning = '\nThis older firmware may be incompatible with newer settings.' if info.get('relation') == 'older' else ''
        if not self.confirm(f"Install v{info['version']} over v{info['current_version']}?\n{self.configuration.currentText()}\nKeep the adapter connected while it restarts.{warning}"):
            self.staged_firmware = None
            self.firmware_flash_button.setEnabled(False)
            self.defer(lambda: self.run(lambda: self.service.api('firmware/cancel', {})))
            return
        self.firmware_operation = True
        self.show_firmware_progress(-1, 'Installing firmware… Keep the adapter connected.')
        self.run(lambda: self.service.api('firmware/install', {'configuration': configuration}, progress=self.firmware_report), self.firmware_complete)

    def firmware_complete(self, result):
        self.firmware_operation = False
        self.staged_firmware = None
        self.firmware_flash_button.setEnabled(False)
        self.firmware_preview.setText('Choose a local UF2 file to see its version before installing.')
        self.show_firmware_progress(100, result.get('firmware', {}).get('message', 'Firmware installed.'))
        self.progress_clear_timer.start(1200)
        self.defer(self.load_all)

    def export_config(self):
        path, _ = QFileDialog.getSaveFileName(self, 'Export Configuration', 'MC-BlueBridge-Backup.bbconfig', 'BlueBridge Configuration (*.bbconfig)')
        if path:
            def work(): Path(path).write_text(json.dumps(self.service.api('config/export'), indent=2))
            self.run(work, lambda _: self.message.setText('Configuration exported.'))

    def import_config(self):
        path, _ = QFileDialog.getOpenFileName(self, 'Import Configuration', '', 'BlueBridge Configuration (*.bbconfig)')
        if path and self.confirm('Replace this adapter configuration with the selected backup?'):
            self.run(lambda: self.service.api('config/import', json.loads(Path(path).read_text())), lambda _: self.defer(self.load_all))

    def reset_config(self):
        if self.confirm('Reset configuration and forget all controllers? Export a backup first if you want to restore them later.'): self.command('config/reset', {})

    def check_install_release(self):
        target = self.volumes.currentData()
        if not isinstance(target, dict) or not target.get('verified'):
            self.update_flash_controls()
            return
        self.install_latest.setText('Checking online firmware for ' + target['model'] + '…')
        def done(release):
            current = self.volumes.currentData()
            if not current or current['fingerprint'] != target['fingerprint']: return
            self.installer_release = release
            self.install_latest.setText('Latest %s firmware: v%s' % (target['model'], release['version']) if release.get('available') else release.get('message', 'No online firmware available. Select a local UF2.'))
            self.update_flash_controls()
        self.run(lambda: bluebridge_release(force=True, edition=target['edition']), done)

    def installer_state(self, result):
        volumes, release = result; self.installer_release = release
        self.render_volumes(volumes); self.install_latest.setText('Latest firmware: v' + release['version'] if release.get('available') else release.get('message', 'Online firmware is not available yet. Select a local UF2 file.')); self.update_flash_controls()

    def render_volumes(self, volumes):
        selected = self.volumes.currentData()
        selected_key = selected.get('fingerprint') if isinstance(selected, dict) else None
        self.volumes.blockSignals(True)
        self.volumes.clear()
        self.volumes.addItem('Select a BOOTSEL device…' if volumes else 'Waiting for a Pico BOOTSEL device…', None)
        for target in volumes:
            self.volumes.addItem(target['label'], target)
            if target['fingerprint'] == selected_key:
                self.volumes.setCurrentIndex(self.volumes.count() - 1)
        self.volumes.blockSignals(False)
        self.update_flash_controls()

    def update_flash_controls(self):
        target = self.volumes.currentData()
        ready = isinstance(target, dict) and target.get('verified', False)
        key = target.get('fingerprint') if ready else None
        if key != self.installer_target_key:
            self.installer_target_key = key
            self.installer_release = {}
            self.install_latest.setText('Check for %s firmware, or select a local UF2.' % target['model'] if ready else 'Select a verified BOOTSEL device before checking or downloading firmware.')
        self.install_check_button.setEnabled(bool(ready))
        manual = self.installer_firmware
        self.install_flash_button.setEnabled(bool(ready and manual and manual['info']['family'] == target['family']))
        self.install_download_button.setEnabled(bool(ready and self.installer_release.get('available') and self.installer_release.get('edition') == target['edition']))
        if self.mode.currentIndex() == 3:
            self.device_indicator.setVisible(bool(ready))
            if ready:
                self.device_indicator.setText('%s BOOTSEL · %s firmware' % (target['family'], target['model']))
            if target and not ready:
                self.install_progress_label.setText('Cannot verify this BOOTSEL device USB identity. Firmware will not be written.')
            elif ready and manual:
                info = manual['info']
                self.install_progress_label.setText('%s v%s%s' % (info['label'], info['version'], '' if info['family'] == target['family'] else ' — does not match the selected device'))

    def poll_installer(self):
        auto = self.auto_installer and self.main_window.is_offline_mode()
        def work():
            volumes = boot_volumes()
            adapters = []
            if auto:
                service = BlueBridgeService()
                try: adapters = service.adapters()
                finally: service.close()
            return volumes, adapters
        def done(result):
            volumes, adapters = result
            self.render_volumes(volumes)
            if adapters:
                self.preferred_adapter = adapters[0]['id']
                self.defer(lambda: self.mode.setCurrentIndex(2))
        self.run(work, done, quiet=True)

    def select_uf2(self):
        def selected(path):
            def work():
                data = Path(path).read_bytes()
                return {'path': path, 'info': _uf2_info(data), 'sha256': hashlib.sha256(data).hexdigest()}
            def done(value):
                self.installer_firmware = value
                self.manual_path.setText(value['path'])
                self.manual_path.show()
                self.update_flash_controls()
            self.installer_firmware = None
            self.manual_path.clear()
            self.update_flash_controls()
            self.run(work, done)
        self.choose_firmware_file(selected)

    def flash(self, online):
        target = self.volumes.currentData()
        if not isinstance(target, dict) or not target.get('verified'):
            self.message.setText('Select a verified BOOTSEL device first.'); return
        try:
            current_target = read_boot_target(target['path'])
        except (OSError, ValueError, RuntimeError) as error:
            self.message.setText('BOOTSEL device is unavailable: ' + str(error))
            self.install_flash_button.setEnabled(False); self.install_download_button.setEnabled(False)
            return
        if not same_boot_target(target, current_target):
            self.message.setText('The BOOTSEL device changed. Select it again.'); return
        release = dict(self.installer_release)
        manual = self.installer_firmware
        if online and (not release.get('available') or release.get('edition') != target['edition']):
            self.message.setText('Check online firmware for the selected device first.'); return
        if not online and (not manual or manual['info']['family'] != target['family']):
            self.message.setText('Select a UF2 that matches the selected BOOTSEL device.'); return
        version = release.get('version') if online else manual['info']['version']
        if not self.confirm('Selected device: %s\nFirmware: %s v%s\n\nConfirm this is a Raspberry Pi %s with wireless support. Flash this device?' % (target['label'], target['model'], version, 'Pico W' if target['edition'] == 'lite' else 'Pico 2 W')): return
        volume = dict(target)
        self.firmware_operation = True
        self.show_firmware_progress(-1, 'Downloading firmware…' if online else 'Validating firmware…')
        def work():
            service = BlueBridgeService()
            try: previous_ids = {a['id'] for a in service.adapters()}
            finally: service.close()
            data = download_bluebridge_release(release) if online else Path(manual['path']).read_bytes()
            if not online and hashlib.sha256(data).hexdigest() != manual['sha256']: raise ValueError('Selected firmware file changed. Select it again.')
            if len(data) > 8 * 1024 * 1024: raise ValueError('Firmware file too large')
            info = _uf2_info(data)
            if online and version_key(info['version']) != version_key(release['version']): raise ValueError('Firmware does not match release tag')
            flash_volume(data, volume, self.firmware_report)
            self.firmware_report(-1, 'Firmware copied. Waiting for the adapter and checking its version…')
            service = BlueBridgeService(); end = time.monotonic() + 60
            while time.monotonic() < end:
                found = service.adapters()
                new_adapter = next((a["id"] for a in found if a["id"] == target["usb_serial"] or str(a["id"]).upper() == target["usb_serial"]), None)
                if new_adapter:
                    service.adapter_id = new_adapter
                    status = service.api('status')['status']
                    service.close()
                    if not status.get('detected') or bluebridge_identity(status)['edition'] != info['edition'] or version_key(status.get('firmware', '0.0.0')) != version_key(info['version']):
                        raise RuntimeError('Firmware copied, but the installed version could not be verified. Reconnect the adapter and check its firmware version.')
                    return new_adapter
                time.sleep(0.5)
            service.close(); return False
        self.run(work, self.flash_complete)

    def flash_complete(self, detected):
        self.firmware_operation = False
        self.show_firmware_progress(100 if detected else 0, 'Firmware installed and version verified.' if detected else 'Firmware copied; restart could not be verified. Reconnect the adapter and select USB to check its version.')
        self.progress_clear_timer.start(1200)
        if detected:
            self.preferred_adapter = detected
            self.defer(lambda: self.mode.setCurrentIndex(2))

    def update_connection_state(self, lightweight=True):
        offline = self.main_window.is_offline_mode()
        self.mode.model().item(1).setEnabled(not offline)
        self.choice_buttons[0].setEnabled(not offline)
        if self.worker: return
        if self.mode.currentIndex() == 1 and (offline or not self.main_window.connection.is_connected()):
            self.pages.hide()
        if self.active and offline and self.mode.currentIndex() in (0, 1):
            self.mode.setCurrentIndex(2)

    def set_tab_active(self, active):
        self.active = bool(active)
        if active:
            self.update_connection_state()
            if self.mode.currentIndex() == 1: self.sync_daemon()
        elif self.tester:
            self.tester.close()
        elif self.capture_callback:
            self.cancel_capture()
        self.sync_diagnostics_polling()

    def shutdown(self):
        self.closing = True; self.timer.stop(); self.capture_timer.stop(); self.diagnostics_timer.stop()
        if self.worker: self.worker.wait()
        if self.service:
            try: self.service.api('capture/stop', {})
            except Exception: pass
            self.service.close()
