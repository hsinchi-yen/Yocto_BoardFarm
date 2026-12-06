"""解析 iperf3 最終摘要，供 Robot Framework keywords 使用。"""

import re


class IperfLogError(ValueError):
    """iperf3 輸出不完整或不符合可判讀格式。"""


class IperfLogParser:
    """以摘要語意解析速率，不依賴輸出位於倒數第幾行。"""

    ROBOT_LIBRARY_SCOPE = "GLOBAL"

    _SUMMARY_RE = re.compile(
        r"^\[SUM\](?:\[(?P<direction>TX-C|RX-C)\])?"
        r"\s+.*?\s(?P<rate>\d+(?:\.\d+)?)"
        r"\s+(?P<unit>[KMG])bits/sec\b.*?"
        r"(?P<role>sender|receiver)\s*$",
        re.MULTILINE,
    )
    _TO_MBITS = {"K": 0.001, "M": 1.0, "G": 1000.0}

    def _summaries(self, output):
        """回傳以 ``(direction, role)`` 為鍵的 Mbits/sec 摘要。"""
        if not isinstance(output, str):
            raise IperfLogError(
                f"iperf3 output must be text, got {type(output).__name__}"
            )

        summaries = {}
        for match in self._SUMMARY_RE.finditer(output):
            key = (match.group("direction"), match.group("role"))
            if key in summaries:
                direction, role = key
                label = f"{direction + ' ' if direction else ''}{role}"
                raise IperfLogError(
                    f"iperf3 summary contains duplicate {label} rows; "
                    "the serial capture may contain output from multiple runs."
                )
            summaries[key] = (
                float(match.group("rate")) * self._TO_MBITS[match.group("unit")]
            )
        return summaries

    @staticmethod
    def _require(summaries, keys):
        """缺欄位時回報可行動的錯誤，而不是洩漏 list index 例外。"""
        missing = [
            f"{direction + ' ' if direction else ''}{role}"
            for direction, role in keys
            if (direction, role) not in summaries
        ]
        if missing:
            raise IperfLogError(
                "iperf3 summary is incomplete; missing "
                + ", ".join(missing)
                + ". The serial capture may have ended on a stale shell prompt "
                "or iperf3 may have failed before printing its summary."
            )
        return tuple(summaries[key] for key in keys)

    def parse_single_direction_rates(self, output):
        """回傳 ``(sender, receiver)``，單位固定為 Mbits/sec。"""
        keys = ((None, "sender"), (None, "receiver"))
        return self._require(self._summaries(output), keys)

    def parse_bidirectional_rates(self, output):
        """回傳 TX/RX 的 sender/receiver，單位固定為 Mbits/sec。"""
        keys = (
            ("TX-C", "sender"),
            ("TX-C", "receiver"),
            ("RX-C", "sender"),
            ("RX-C", "receiver"),
        )
        return self._require(self._summaries(output), keys)
