import os, pathlib
from playwright.sync_api import sync_playwright

D = pathlib.Path("C:/build_ws/xiyuan_130/docs/design")
HTML = D / "cainiao_ui.html"
OUT = {
    "#pA": "cainiao_ui_A_login.png",
    "#pB": "cainiao_ui_B_login.png",
    "#pC": "cainiao_ui_C_login.png",
    "#pD": "cainiao_ui_D_home.png",
}

def launch(p):
    cands = [
        os.path.expanduser("~/AppData/Local/ms-playwright/chromium-1248/chrome-win64/chrome.exe"),
        os.path.expanduser("~/AppData/Local/ms-playwright/chromium-1248/chrome-win/chrome.exe"),
        r"C:\Program Files\Google\Chrome\Application\chrome.exe",
        r"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe",
    ]
    for exe in cands:
        if os.path.exists(exe):
            try:
                return p.chromium.launch(headless=True, executable_path=exe)
            except Exception as e:
                print("fail", exe, e)
    return p.chromium.launch(headless=True, channel="msedge")

with sync_playwright() as p:
    b = launch(p)
    pg = b.new_page(viewport={"width": 1800, "height": 1500}, device_scale_factor=2)
    pg.goto(HTML.as_uri(), wait_until="networkidle")
    pg.wait_for_timeout(600)
    for sel, name in OUT.items():
        el = pg.query_selector(sel)
        if el is None:
            print("MISSING", sel); continue
        el.screenshot(path=str(D / name))
        print("shot", name)
    b.close()
