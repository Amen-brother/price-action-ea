"""Writes tests/<name>.ini Strategy Tester configs: defaults from presets/PriceActionEA_v2.set + per-test overrides."""
import os

BASE = dict(l.strip().split('=', 1) for l in open('presets/PriceActionEA_v2.set', encoding='utf-8') if '=' in l and not l.startswith(';'))
B = {"InpBE_R": "1.0"}  # winner so far: momentum filter + breakeven at 1R
NOBTC = {**B, "InpSymbols": "XAUUSD,EURUSD,GBPUSD,USDJPY,USDCHF,AUDUSD,USDCAD,NZDUSD,US30"}
R20 = {**NOBTC, "InpTargetMode": "2", "InpFixedRR": "20.0", "InpMaxRR": "30.0"}
T1 = {**R20, "InpTrailR": "1.0"}  # current best (DEMO settings)
MORE_SYMS = NOBTC["InpSymbols"] + ",EURJPY,GBPJPY,AUDJPY,EURGBP,XAGUSD,US500,USTEC"
DEMO = {**T1, "InpTrendMode": "1"}  # current demo settings
ZR = {**NOBTC, "InpTrendMode": "1", "InpZoneRecovery": "true", "InpMaxRiskPct": "100"}
TESTS = {
    "ZR_lvl4":   {**ZR, "InpZRMaxLevels": "4"},
    "ZR_lvl6":   {**ZR, "InpZRMaxLevels": "6"},
    "ZR_lvl10":  {**ZR, "InpZRMaxLevels": "10"},
    "M_flat4":      {**DEMO, "InpRiskPct": "4.0"},
    "M_x2_nocap":   {**DEMO, "InpMartiMult": "2.0", "InpMartiCapPct": "1000", "InpMaxRiskPct": "1000"},
    "M_x2_cap20":   {**DEMO, "InpMartiMult": "2.0", "InpMartiCapPct": "20", "InpMaxRiskPct": "20"},
    "M_x15_cap10":  {**DEMO, "InpMartiMult": "1.5", "InpMartiCapPct": "10", "InpMaxRiskPct": "10"},
    "Y_base":    {**DEMO},
    "Y_cont":    {**DEMO, "InpContinuation": "true"},
    "Y_swing2":  {**DEMO, "InpSwingStrength": "2"},
    "Y_displ07": {**DEMO, "InpDisplATR": "0.7"},
    "Y_per2":    {**DEMO, "InpMaxPerSymbol": "2"},
    "Y_m30":     {**DEMO, "InpTF": "30"},
    "X_m5":         {**T1, "InpTF": "5"},
    "X_moresyms":   {**T1, "InpSymbols": MORE_SYMS},
    "X_nosession":  {**T1, "InpUseSessions": "false"},
    "X_moreopen":   {**T1, "InpMaxOpenTrades": "8", "InpMaxPerCurrency": "3"},
    "X_trendloose": {**T1, "InpTrendMode": "1"},
    "R20_trail1":  {**R20, "InpTrailR": "1.0"},
    "R20_trail2":  {**R20, "InpTrailR": "2.0"},
    "R20_trail3":  {**R20, "InpTrailR": "3.0"},
    "R20_half3":   {**R20, "InpPartialR": "3.0", "InpPartialPct": "50.0", "InpTrailR": "3.0"},
    "B_2pct":      {**B},
    "B_noBTC":     {**B, "InpSymbols": "XAUUSD,EURUSD,GBPUSD,USDJPY,USDCHF,AUDUSD,USDCAD,NZDUSD,US30"},
    "B_1pct":      {**B, "InpRiskPct": "1.0"},
}
FROM, TO, MODEL = "2025.01.01", "2026.10.09", "1"

os.makedirs('tests', exist_ok=True)
for name, over in TESTS.items():
    inputs = {**BASE, **over, "InpTag": name, "InpDraw": "false"}
    lines = ["[Tester]", r"Expert=PriceActionEA\PriceActionEA.ex5", "Symbol=XAUUSDc", "Period=M15",
             f"Model={MODEL}", f"FromDate={FROM}", f"ToDate={TO}", "ForwardMode=0", "Deposit=10000",
             "Currency=USC", "Leverage=1:2000", "ExecutionMode=0", "Optimization=0", "Visual=0",
             "UseLocal=1", "UseRemote=0", "UseCloud=0", f"Report=PA_{name}", "ReplaceReport=1",
             "ShutdownTerminal=1", "", "[TesterInputs]"]
    lines += [f"{k}={v}" for k, v in inputs.items()]
    open(f"tests/{name}.ini", "w", encoding="utf-8").write("\n".join(lines) + "\n")
    print("wrote", name)
