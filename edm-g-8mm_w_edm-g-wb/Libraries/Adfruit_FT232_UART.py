from FT232H_Mode_Manager import FT232HModeManager


class Adfruit_FT232_UART:
    """
    Library for UART communication using FT232H
    All public methods will be available as Robot Framework keywords
    """
    ROBOT_LIBRARY_SCOPE = 'TEST SUITE'
    def __init__(self, mode_manager=None):
        self._mode_manager = mode_manager or FT232HModeManager()

    def prepare_ft232h_uart_mode(self, timeout=10.0):
        """Bind the FT232H to ftdi_sio and return its current ttyUSB path."""
        return self._mode_manager.bind_uart_driver(timeout=float(timeout))

    def reinitialize_ftdi_device(self):
        """Backward-compatible alias that now returns the discovered tty path."""
        return self.prepare_ft232h_uart_mode()

    def cleanup(self):
        """UART ownership belongs to the kernel; there is no PyFtdi handle."""
        return True
