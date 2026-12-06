# Yocto_BoardFarm

One-bundle snapshot of the board-farm CI/CD workspace: Robot Framework regression
suites for the Yocto and Debian rigs, plus the TestFarmDashBoard Jenkins dashboard.
Snapshot taken 2026-12-06. Each suite folder was its own Gitea repo; here they are
plain folders (no submodules, no per-repo history).

| Folder | Content |
|---|---|
| `edm-g-8mp_w_edm-g-wb` | Yocto suite, EDM-G-8MP |
| `edm-g-8mm_w_edm-g-wb` | Yocto suite, EDM-G-8MM |
| `pico-imx8mm_w_pico-pi-8m` | Yocto suite, PICO-IMX8MM |
| `edm-imx6_w_edm_fairy` | Yocto suite, EDM-IMX6 |
| `pico-imx7_w_pico_pi` | Yocto suite, PICO-IMX7 |
| `pico-imx6_w_pico-nymph` | Yocto suite, PICO-IMX6 |
| `pico-imx6ul_w_pico_pi_fl` | Yocto suite, PICO-IMX6UL |
| `dbn_*` | Debian suites (8MP, 8MM, PICO-IMX8MM) |
| `TestFarmDashBoard` | Jenkins test-farm dashboard (Node.js; run `npm install`) |

Not included: per-repo `.git`, `pico-imx7_w_pico_pi/Results_local/` (local run logs),
`node_modules/`, `.claude/`.

## Credentials removed

Secrets were replaced with placeholders. Set the real values before running:

| Placeholder | Where | What |
|---|---|---|
| `CHANGE_ME_JENKINS_PASSWORD` | `*/Resources/OS_Image_Download_Via_SCP.robot` `${PASSWORD}` | Build-server login (keep the `password\=` escaping if the value has `=`) |
| `CHANGE_ME_WIFI_PASSPHRASE` | `*/Resources/Wifi_Connection_test.robot` `${WIFI_PASSPHRASE}` | Test AP passphrase |
| `CHANGE_ME_TETHER_PASSWORD` | `*/Resources/Wifi_Connection_test.robot` `${WIFI_TETHER_PWD}` | DUT hotspot passphrase (8+ chars) |
| `CHANGE_ME_DEBIAN_PASSWORD` | `dbn_*/Resources/Common_Params.robot` `${Debian_PW}` | Debian image user password |
| `CHANGE_ME_RIG_USER` | `TestFarmDashBoard/one-click-agent.sh` `AGENT_USER` | Linux account the Jenkins agent runs as on the rig PC |

`TestFarmDashBoard/data/config.json` (Jenkins URL, user, API token) is git-ignored; create it from the dashboard's config page.
`<rig-user>` in comments stands for the rig PC's login account.
