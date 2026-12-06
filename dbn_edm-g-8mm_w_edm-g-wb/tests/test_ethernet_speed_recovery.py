"""Ethernet 速率測試的連鎖失敗回歸測試。"""
from pathlib import Path
import re
import unittest


REPO_ROOT = Path(__file__).resolve().parents[1]
SUITES = (
    REPO_ROOT / "Tests/dbn_edm-g-8mm_w_edm-g-wb_CICD_REG.robot",
    REPO_ROOT / "Tests/dbn_edm-g-8mm_w_edm-g-wb_CICD_REG_Gherkin.robot",
)
CASE_NAME = "TS07 Giga LAN - Auto-Negotiation 10/100/1000 Base-T / LED indicators"
NEXT_CASE_PREFIX = "TS07 Giga LAN - TX Ethernet performance"


def extract_auto_negotiation_case(suite_text: str) -> str:
    """擷取 Auto-Negotiation case，避免測試誤掃到其他案例。"""
    start = suite_text.index(CASE_NAME)
    end = suite_text.index(NEXT_CASE_PREFIX, start)
    return suite_text[start:end]


class EthernetSpeedRecoveryTests(unittest.TestCase):
    def test_auto_negotiation_case_always_restores_gigabit_link(self):
        """中途 iperf 失敗時，兩種 suite 都必須以 teardown 恢復 Auto-Negotiation。"""
        for suite_path in SUITES:
            with self.subTest(suite=suite_path.name):
                case_body = extract_auto_negotiation_case(
                    suite_path.read_text(encoding="utf-8")
                )
                self.assertRegex(
                    case_body,
                    re.compile(
                        r"^\s*\[Teardown\]\s+Restore Ethernet Autoneg\s*$",
                        re.MULTILINE,
                    ),
                    msg=(
                        f"{suite_path.name} 未設定 Auto-Negotiation teardown；"
                        "若 10/100Mb iperf 先失敗，後續 1Gbps 測試會沿用低速 link。"
                    ),
                )

    def test_each_speed_change_waits_until_iperf_host_is_reachable(self):
        """Link Up 不代表 route/DHCP 已恢復，speed keyword 必須等待 iperf host。"""
        resource = (
            REPO_ROOT / "Resources/Eth_Speed_Change.robot"
        ).read_text(encoding="utf-8")
        speed_start = resource.index("Set Ethernet Link Speed")
        speed_end = resource.index("\nWait For Ethernet Reachable\n", speed_start)
        speed_body = resource[speed_start:speed_end]
        self.assertIn("    Wait For Ethernet Reachable", speed_body)

    def test_restore_keyword_enables_autoneg_and_waits_for_route(self):
        """Teardown 必須直接開 autoneg，並等 link 與 route 都恢復。"""
        resource = (
            REPO_ROOT / "Resources/Eth_Speed_Change.robot"
        ).read_text(encoding="utf-8")
        start = resource.index("Restore Ethernet Autoneg")
        end = resource.index("Set 10Mb Test", start)
        keyword_body = resource[start:end]
        self.assertRegex(
            keyword_body,
            re.compile(r"ethtool -s \$\{ETH_INF\} autoneg on"),
        )
        self.assertIn("Read Serial Until Regexp", keyword_body)
        self.assertIn("Wait For Ethernet Reachable", keyword_body)


if __name__ == "__main__":
    unittest.main()
