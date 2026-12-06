# BLE Throughput Report — New vs Old Script, Kernel 6.6 vs 6.18

Date: 2026-12-04 · Test case: TS08 Bluetooth BLE Throughput 1M PHY (Robot Framework) · 7 Yocto test rigs

## Test setup

| Item | Setting |
|---|---|
| Kernels | 6.6.52 (Yocto 5.0 scarthgap #393) and 6.18.37 (wrynose #202) |
| New script | `RF_TestScripts/rf_ble_test_logger.sh` + `rf_show_test_result.sh` (2026-12-03) |
| Old script | `RF_TestScripts/rf_scriptbak/` (20250113 version), run unmodified |
| Robot side | Same for both scripts: 90 s read wait, clean-up + simulator disconnect before every try, up to 3 tries per run |
| Simulators | One per rig, none shared |
| Concurrency | All 7 rigs at the same time, 3 runs per rig per round |
| Throughput formula | Identical in both scripts: packets × 251 / time (KB/s shown below) |

| Rig | DUT | Simulator MAC |
|---|---|---|
| 1 | EDM-G-8MP | D0:28:3F:B0:44:4F |
| 2 | EDM-G-8MM | C1:E3:A6:F8:A4:7B |
| 3 | PICO-IMX8MM | F8:6F:46:FD:44:84 |
| 4 | EDM-IMX6 | D3:03:09:2C:5A:99 |
| 5 | PICO-IMX7 | F9:89:96:43:6D:86 |
| 6 | PICO-IMX6 | CF:2B:14:8B:CE:77 |
| 7 | PICO-IMX6UL | D1:23:C0:E3:E3:81 |

Round order (crossover, so the environment is checked by running 6.6 twice):

| Round | Time | Kernel | Script |
|---|---|---|---|
| A1 | 16:16–16:25 | 6.6.52 | New |
| B | 16:41–17:00 | 6.18.37 | New |
| Old-B | 17:00–17:10 | 6.18.37 | Old |
| A2 | 17:22–17:30 | 6.6.52 | New |
| Old-A | 17:30–17:35 | 6.6.52 | Old |

---

## 1. New script

### 1.1 Kernel 6.6.52 (rounds A1 and A2), KB/s

| Rig | DUT | A1 runs | A1 avg | A2 runs | A2 avg | A1–A2 gap | 6.6 avg (A1+A2) |
|---|---|---|---|---|---|---|---|
| 1 | EDM-G-8MP | 15.83 (try 2) / 16.76 / FAIL | 16.30 | 15.15 (try 2) / 12.57 (try 3) / 16.58 | 14.77 | 1.53 | **15.38** |
| 2 | EDM-G-8MM | 20.65 / 20.50 / 23.76 | 21.64 | 20.73 / 21.75 / 23.90 | 22.13 | 0.49 | **21.88** |
| 3 | PICO-IMX8MM | 15.21 / 17.80 / 15.38 (try 2) | 16.13 | 10.69 / 21.11 / 17.55 | 16.45 | 0.32 | **16.29** |
| 4 | EDM-IMX6 | 16.55 / 18.42 / 22.07 | 19.01 | 18.75 / 21.43 / 22.94 | 21.04 | 2.03 | **20.03** |
| 5 | PICO-IMX7 | 20.43 / 25.12 / 26.45 | 24.00 | 22.53 / 22.21 / 25.54 (try 2) | 23.43 | 0.57 | **23.71** |
| 6 | PICO-IMX6 | 20.42 / 19.22 / 17.51 | 19.05 | 19.39 / 21.31 (try 3) / 24.65 | 21.78 | 2.73 | **20.42** |
| 7 | PICO-IMX6UL | 19.84 / 21.03 / 23.25 (try 3) | 21.37 | 19.53 / 23.15 / 23.94 | 22.21 | 0.84 | **21.79** |
| | **All 7** | | | | | | **19.93** |

### 1.2 Kernel 6.18.37 (round B), KB/s

| Rig | DUT | B runs | 6.18 avg |
|---|---|---|---|
| 1 | EDM-G-8MP | 8.24 / 17.51 (try 2) / 16.31 | **14.02** |
| 2 | EDM-G-8MM | 19.14 / 22.02 / 22.81 | **21.32** |
| 3 | PICO-IMX8MM | 16.34 (try 2) / 14.29 (try 2) / 17.37 | **16.00** |
| 4 | EDM-IMX6 | 23.39 / 20.39 / 20.97 | **21.58** |
| 5 | PICO-IMX7 | 24.65 / 22.43 / 21.48 | **22.85** |
| 6 | PICO-IMX6 | 21.23 / 22.38 / 20.03 | **21.21** |
| 7 | PICO-IMX6UL | FAIL / FAIL / FAIL | **FAIL** |

### 1.3 New script: 6.6 vs 6.18

| Rig | DUT | 6.6 avg | 6.18 avg | Difference | 6.6 A1–A2 gap (noise) | Verdict |
|---|---|---|---|---|---|---|
| 1 | EDM-G-8MP | 15.38 | 14.02 | −1.36 (−9%) | 1.53 | Within noise |
| 2 | EDM-G-8MM | 21.88 | 21.32 | −0.56 (−3%) | 0.49 | Within noise |
| 3 | PICO-IMX8MM | 16.29 | 16.00 | −0.29 (−2%) | 0.32 | Within noise |
| 4 | EDM-IMX6 | 20.03 | 21.58 | +1.55 (+8%) | 2.03 | Within noise |
| 5 | PICO-IMX7 | 23.71 | 22.85 | −0.86 (−4%) | 0.57 | Within noise |
| 6 | PICO-IMX6 | 20.42 | 21.21 | +0.79 (+4%) | 2.73 | Within noise |
| 7 | PICO-IMX6UL | 21.79 | **FAIL** | — | 0.84 | **6.18 broken on this platform** |
| | Rigs 1–6 | 19.62 | 19.50 | −0.6% | | No kernel difference |

| Reliability | 6.6 (A1+A2) | 6.18 (B) | 6.18, rigs 1–6 only |
|---|---|---|---|
| Runs passed | 41/42 (98%) | 18/21 (86%) | 18/18 (100%) |
| Passed on first try | 34/42 (81%) | 15/21 (71%) | 15/18 (83%) |
| Failed tries | 10 connect-fail, 1 ServicesResolved, 2 no result within 90 s (Rig 7) | Rig 7: 6 no result within 90 s, 1 "could not stop discovery", 1 aborted, 1 no value; others: 2 ServicesResolved, 1 connect-fail | |
| Typical BLE read time | 41–67 s | 46–77 s | |

### 1.4 New script findings

1. **Rigs 1–6: no throughput difference between 6.6 and 6.18.** Every per-rig difference is about as large as the difference between the two 6.6 rounds A1 and A2. On average 6.18 is 0.6% lower, which is noise.
2. **Rig 7 PICO-IMX6UL fails on 6.18 only.** 0/3 on 6.18 against 6/6 on 6.6, with the same simulator and setup. Most tries waited the full 90 s without a result; others reported "could not stop discovery". It also gave 5.25 and 2.93 KB/s on 6.18 earlier in the day. This looks like a 6.18 Bluetooth problem on i.MX6UL; not yet root-caused.
3. **6.18 runs take about 10 s longer** (46–77 s against 41–67 s on 6.6). With the old 60 s Robot wait many of these would have timed out; the 90 s wait covers them.
4. **Remaining retries are connection setup on the rig's own simulator**, mostly Rig 1 (8MP). There is no contention any more.

---

## 2. Old script

### 2.1 Kernel 6.6.52 (round Old-A), KB/s

| Rig | DUT | Runs | Avg | Jenkins history (old script, 6.6 builds #5–#8) |
|---|---|---|---|---|
| 1 | EDM-G-8MP | 1.06 / 1.79 / 2.88 | **1.91** | 2.06 |
| 2 | EDM-G-8MM | 3.35 / 4.59 / 5.67 | **4.54** | 5.11 |
| 3 | PICO-IMX8MM | 2.50 / 3.27 / 2.95 | **2.91** | 5.33 |
| 4 | EDM-IMX6 | 4.30 / 4.92 / 3.35 | **4.19** | 6.36 |
| 5 | PICO-IMX7 | 7.77 / 5.27 / 6.60 | **6.55** | 6.74 |
| 6 | PICO-IMX6 | 3.33 / 4.12 / 3.13 | **3.53** | 3.51 |
| 7 | PICO-IMX6UL | 3.55 / 8.16 (try 2) / 5.44 | **5.72** | 3.81 |
| | **All 7** | | **4.19** | 4.70 |

Runs passed: 21/21. Passed on first try: 20/21. BLE read time: 37–40 s.

### 2.2 Kernel 6.18.37 (round Old-B)

| Rig | DUT | Result |
|---|---|---|
| 1–7 | All | **FAIL / FAIL / FAIL** |

Runs passed: 0/21. All 63 tries failed with "No BLE throughput was reported – the line carried no value". The script ran to completion in about 38 s each time but captured no notification data. This matches the Jenkins history, where every old-script run on 6.18 failed.

### 2.3 Old script findings

1. **On 6.6 the old script works but is slow:** 1.9–6.6 KB/s, consistent with the Jenkins history.
2. **On 6.18 the old script does not work at all:** 0/21 on every platform.
3. The old script reports a high first-try pass rate on 6.6 because it never checks whether the connection or notifications actually came up. It measures whatever arrives in its fixed 10 s window.

---

## 3. New vs old script

| Rig | DUT | 6.6 old | 6.6 new | Improvement on 6.6 | 6.18 old | 6.18 new |
|---|---|---|---|---|---|---|
| 1 | EDM-G-8MP | 1.91 | 15.38 | ×8.1 | FAIL | 14.02 |
| 2 | EDM-G-8MM | 4.54 | 21.88 | ×4.8 | FAIL | 21.32 |
| 3 | PICO-IMX8MM | 2.91 | 16.29 | ×5.6 | FAIL | 16.00 |
| 4 | EDM-IMX6 | 4.19 | 20.03 | ×4.8 | FAIL | 21.58 |
| 5 | PICO-IMX7 | 6.55 | 23.71 | ×3.6 | FAIL | 22.85 |
| 6 | PICO-IMX6 | 3.53 | 20.42 | ×5.8 | FAIL | 21.21 |
| 7 | PICO-IMX6UL | 5.72 | 21.79 | ×3.8 | FAIL | FAIL |
| | **All 7** | **4.19** | **19.93** | **×4.8** | **0/21 PASS** | **18/21 PASS** |

| Item | Old script | New script |
|---|---|---|
| Works with the current Robot test case | Yes | Yes |
| Typical run time | 37–40 s | 41–77 s |
| On failure | Empty values → "No BLE throughput was reported" (no cause given) | 0.00 plus a specific error (not found, Connected, ServicesResolved, …) |
| 6.6 | Works, 1.9–6.6 KB/s | Works, 15–24 KB/s |
| 6.18 | Does not work | Works on 6 of 7 platforms |

## 4. Conclusions

1. **The new script is a large improvement:** about 4.8× faster on 6.6 (19.93 against 4.19 KB/s), and it makes BLE testing work on 6.18, where the old script fails every time.
2. **For the new script, 6.6 vs 6.18 makes no difference on rigs 1–6.** The kernel differences are within the measured run-to-run noise.
3. **25 KB/s target:** no rig reaches it on average. Best are PICO-IMX7 (23.7) and EDM-G-8MM (21.9); lowest are EDM-G-8MP (14–15) and PICO-IMX8MM (16).

## 5. Open issues

| # | Issue | Evidence | Suggested next step |
|---|---|---|---|
| 1 | PICO-IMX6UL BLE fails on 6.18 | 0/3 in round B, 5.25 and 2.93 KB/s earlier; 6/6 on 6.6 | Investigate 6.18 Bluetooth on i.MX6UL (logs in /tmp/testlog_bluetoothctl.log on the DUT) |
| 2 | Connection setup retries on Rig 1 (8MP) | Most of the "did not reach Connected=true" tries | Check the position of simulator D0:28:3F:B0:44:4F or swap the module |
| 3 | Throughput below the 25 KB/s target on all rigs | All 7 rigs average 14–24 | Decide whether the target fits 1M PHY with a 15 ms interval, or tune further |
| 4 | Post-flash login fails on 6.18 for 8MP and 8MM | TS01 FAIL after a good flash (systemd restarts right after first login) | Separate investigation, not BLE related |
