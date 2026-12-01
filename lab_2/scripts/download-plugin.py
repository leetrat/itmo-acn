import io
import json
import pathlib
import shutil
import tempfile
import urllib.request
import zipfile

VERSION = "5.0.4"
BASE = "https://grafana.com"
PLUGIN_ID = "alexanderzobnin-zabbix-app"


def main() -> None:
    versions = urllib.request.urlopen(f"{BASE}/api/plugins/{PLUGIN_ID}/versions", timeout=30)
    items = json.load(versions)["items"]
    item = next(x for x in items if x["version"] == VERSION)
    url = BASE + item["packages"]["linux-amd64"]["downloadUrl"]

    out = pathlib.Path(tempfile.gettempdir()) / f"zabbix-plugin-{VERSION.replace('.', '')}"
    shutil.rmtree(out, ignore_errors=True)
    data = urllib.request.urlopen(url, timeout=180).read()
    zipfile.ZipFile(io.BytesIO(data)).extractall(out)
    print(f"Плагин {VERSION} распакован: {out / PLUGIN_ID}")


if __name__ == "__main__":
    main()
