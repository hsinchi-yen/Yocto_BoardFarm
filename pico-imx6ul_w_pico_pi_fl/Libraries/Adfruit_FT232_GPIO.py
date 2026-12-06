import os

from FT232H_Mode_Manager import FT232HModeManager

class Adfruit_FT232_GPIO:
    ROBOT_LIBRARY_SCOPE = 'TEST SUITE'
    PIN_BITS = {
        'D4': 4, 'D5': 5, 'D6': 6, 'D7': 7,
        'C0': 8, 'C1': 9, 'C2': 10, 'C3': 11,
        'C4': 12, 'C5': 13, 'C6': 14, 'C7': 15,
    }
    VALID_PINS = tuple(PIN_BITS)

    def __init__(self, controller_factory=None, mode_manager=None):
        self._controller_factory = controller_factory
        self._mode_manager = mode_manager or FT232HModeManager()
        self.controller = None
        self.directions = 0
        self.output_value = 0
        self.initialized = False

    def _pin_mask(self, pin_id):
        """Map a pin name to its FT232H MPSSE bit mask."""
        if pin_id not in self.VALID_PINS:
            raise ValueError(
                f"Invalid pin_id: {pin_id}. Valid pins are: {list(self.VALID_PINS)}"
            )
        if not self.initialized or self.controller is None:
            self.initialize_gpio_mode()
        return 1 << self.PIN_BITS[pin_id]

    def initialize_gpio_mode(self):
        """Detach ftdi_sio and open an explicitly closable PyFtdi GPIO port."""
        if self.initialized and self.controller is not None:
            return True

        # ftdi_sio may leave an RX-overrun flag latched when the same FT232H
        # interface changes from UART to MPSSE.  Reset and purge the hardware
        # before GpioMpsseController performs its first status read; merely
        # flushing PyFtdi's device cache does not clear the FTDI FIFO/status.
        self._mode_manager.prepare_gpio_mode()
        try:
            if self._controller_factory is None:
                from pyftdi.gpio import GpioMpsseController
                from pyftdi.usbtools import UsbTools

                UsbTools.flush_cache()
                controller = GpioMpsseController()
            else:
                controller = self._controller_factory()
            controller.configure(
                os.environ.get('FT232H_URL', 'ftdi://ftdi:232h:1/1'),
                direction=0,
                initial=0,
                frequency=1_000_000,
            )
        except Exception:
            # Do not strand the device without a kernel driver after a failed
            # GPIO initialization.
            self._mode_manager.bind_uart_driver()
            raise

        self.controller = controller
        self.directions = 0
        self.output_value = 0
        self.initialized = True
        return True

    def set_pin_as_input(self, pin_id):
        """Set a GPIO pin as an input"""
        mask = self._pin_mask(pin_id)
        self.directions &= ~mask
        self.controller.set_direction(mask, 0)
        # GpioMpsseController._update_direction() is a no-op in MPSSE mode -
        # its own source says direction only takes effect with the next GPIO
        # command. set_pin_high/low() cover that for set_pin_as_output(), but
        # nothing followed set_direction() here, so the FT232H kept driving
        # its last output value (from whatever preceded this call) instead of
        # actually going high-Z. Confirmed on hardware 2026-08-28 on both the
        # edm-g-8mm and edm-g-8mp rigs: without this write, read_pin() after
        # this call stayed stuck at the pin's last driven level regardless of
        # what the far end was doing.
        self.controller.write(self.output_value)

    def set_pin_as_output(self, pin_id):
        """Set a GPIO pin as an output"""
        mask = self._pin_mask(pin_id)
        self.directions |= mask
        self.controller.set_direction(mask, mask)

    def read_pin(self, pin_id):
        """Read the current state of a GPIO pin"""
        mask = self._pin_mask(pin_id)
        sample = self.controller.read()
        if isinstance(sample, (tuple, list, bytes, bytearray)):
            sample = sample[0]
        return bool(sample & mask)

    def set_pin_high(self, pin_id):
        """Set the GPIO pin to a high state"""
        mask = self._pin_mask(pin_id)
        if not self.directions & mask:
            self.set_pin_as_output(pin_id)
        self.output_value |= mask
        self.controller.write(self.output_value)

    def set_pin_low(self, pin_id):
        """Set the GPIO pin to a low state"""
        mask = self._pin_mask(pin_id)
        if not self.directions & mask:
            self.set_pin_as_output(pin_id)
        self.output_value &= ~mask
        self.controller.write(self.output_value)

    def release_ft232h_gpio_mode(self):
        """Close PyFtdi and restore the FT232H UART device without replugging."""
        if self.controller is not None:
            self.controller.close()
            self.controller = None
        self.initialized = False
        self.directions = 0
        self.output_value = 0
        try:
            from pyftdi.usbtools import UsbTools

            UsbTools.flush_cache()
        except ImportError:
            pass
        return self._mode_manager.bind_uart_driver()

    def cleanup(self):
        """Backward-compatible alias for releasing GPIO mode."""
        return self.release_ft232h_gpio_mode()

    def __del__(self):
        # Interpreter shutdown is too late to invoke sudo reliably.  Robot
        # calls Release FT232H GPIO Mode from the testcase teardown.
        if getattr(self, 'controller', None) is not None:
            try:
                self.controller.close()
            except Exception:
                pass
