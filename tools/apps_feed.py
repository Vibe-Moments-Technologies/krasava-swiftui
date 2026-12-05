#!/usr/bin/env python3
"""
tools/apps_feed.py — генерация единого AltStore/GBox-источника (apps.json).

Как это работает:

  * в источнике лежит по одной записи на канал (stable, rc, beta, preview);
  * каждый прогон CI добавляет или заменяет ТОЛЬКО запись своего канала;
  * остальные записи берутся из уже опубликованного apps.json на gh-pages,
    поэтому preview-сборка не стирает стабильную;
  * запись появляется только после того, как релиз реально опубликован —
    скрипт вызывается из воркфлоу уже после `gh release create`;
  * записи, чей файл больше не отдаётся релизом (404/410), выпадают из
    источника: показываем только то, что действительно можно скачать.

Использование:
    python3 tools/apps_feed.py --channel preview --version 26.1.0-dev.7 --out-dir dist_source
"""

from __future__ import annotations

import argparse
import json
import sys
import urllib.error
import urllib.request
from datetime import datetime, timezone
from pathlib import Path

REPO = "Vibe-Moments-Technologies/krasava-swiftui"
BUNDLE_ID = "ru.vibemoments.krasavaswiftui"
DEVELOPER_NAME = "Vibe Moments Technologies"
TINT_COLOR = "2E666D"
SOURCE_URL = f"https://raw.githubusercontent.com/{REPO}/gh-pages/apps.json"

ICON_URL = (
    f"https://raw.githubusercontent.com/{REPO}/main/"
    "KrasavaSwiftUI/Resources/Assets.xcassets/BrandIcon.imageset/BrandIcon-1024.png"
)

APP_DESCRIPTION = (
    "Расписание РТУ МИРЭА: лента дня, мини-календарь, заметки, напоминания "
    "и виджеты. Неофициальное приложение."
)

# Имя записи в источнике. По нему пользователь различает сборки в GBox.
CHANNEL_NAMES = {
    "stable": "Krasava SwiftUI",
    "rc": "Krasava SwiftUI (RC)",
    "beta": "Krasava SwiftUI (Beta)",
    "preview": "Krasava SwiftUI (Dev)",
}

# Порядок записей в источнике: от стабильной к самой свежей.
CHANNEL_ORDER = ["stable", "rc", "beta", "preview"]


def download_url(channel: str, version: str) -> str:
    """Прямая ссылка на IPA конкретного канала.

    Имена файлов совпадают с tools/package_ipa.sh: stable — без суффикса,
    beta/rc — с версией, preview — с префиксом preview.
    """
    if channel == "stable":
        return f"https://github.com/{REPO}/releases/latest/download/KrasavaSwiftUI.ipa"
    if channel in ("beta", "rc"):
        return (
            f"https://github.com/{REPO}/releases/download/v{version}/"
            f"KrasavaSwiftUI-v{version}.ipa"
        )
    return f"https://github.com/{REPO}/releases/download/preview/KrasavaSwiftUI-preview.ipa"


def fetch_published() -> list[dict]:
    """Опубликованный источник с gh-pages. Пустой список, если он ещё не создан."""
    request = urllib.request.Request(
        SOURCE_URL,
        headers={"User-Agent": "krasava-swiftui-apps-feed"},
    )
    try:
        with urllib.request.urlopen(request, timeout=20) as response:
            payload = json.loads(response.read().decode("utf-8"))
        apps = payload.get("apps", [])
        return apps if isinstance(apps, list) else []
    except Exception as error:  # noqa: BLE001 — сеть/404/битый JSON одинаково не критичны
        print(f"WARN: опубликованный apps.json не прочитан ({error})", file=sys.stderr)
        return []


def is_live(url: str) -> bool:
    """Отдаётся ли файл релизом.

    404/410 — записи больше нет, её нужно убрать. Любая другая ошибка сети
    не повод терять запись: она могла быть опубликована и просто недоступна
    в этот момент.
    """
    request = urllib.request.Request(url, method="HEAD")
    try:
        with urllib.request.urlopen(request, timeout=15):
            return True
    except urllib.error.HTTPError as error:
        return error.code not in (404, 410)
    except Exception:  # noqa: BLE001
        return True


def build_entry(channel: str, version: str, now: datetime) -> dict:
    # Канал/сборку/дату дублируем в описании: в GBox видно, что установлено,
    # не открывая приложение.
    description = (
        f"{APP_DESCRIPTION}\n\n"
        f"Канал: {channel}\n"
        f"Сборка: {version}\n"
        f"Обновлено: {now.strftime('%Y-%m-%d %H:%M UTC')}"
    )
    return {
        "name": CHANNEL_NAMES[channel],
        "bundleIdentifier": BUNDLE_ID,
        "developerName": DEVELOPER_NAME,
        "localizedDescription": description,
        "iconURL": ICON_URL,
        "version": version,
        "versionDate": now.isoformat(),
        "downloadURL": download_url(channel, version),
        "tintColor": TINT_COLOR,
        # Не поле AltStore: по нему скрипт понимает, какую запись заменять.
        "channel": channel,
    }


def build_source(channel: str, version: str, now: datetime) -> dict:
    entry = build_entry(channel, version, now)

    kept: list[dict] = []
    for app in fetch_published():
        if not isinstance(app, dict):
            continue
        other = app.get("channel")
        # Свой канал заменяем, неизвестные (legacy) вычищаем.
        if other not in CHANNEL_ORDER or other == channel:
            continue
        # Запись должна оставаться доступной для скачивания.
        if not is_live(app.get("downloadURL", "")):
            print(f"WARN: {other} больше не скачивается — убираю из источника", file=sys.stderr)
            continue
        kept.append({
            **app,
            "bundleIdentifier": BUNDLE_ID,
            "developerName": DEVELOPER_NAME,
        })

    kept.append(entry)
    kept.sort(key=lambda app: CHANNEL_ORDER.index(app["channel"]))

    return {
        "name": "Krasava SwiftUI",
        "identifier": "krasava-swiftui",
        "sourceURL": SOURCE_URL,
        "apps": kept,
    }


def main() -> int:
    parser = argparse.ArgumentParser(description="Единый AltStore/GBox-источник")
    parser.add_argument("--channel", required=True, choices=CHANNEL_ORDER)
    parser.add_argument("--version", required=True)
    parser.add_argument("--out-dir", default="dist_source")
    args = parser.parse_args()

    source = build_source(args.channel, args.version, datetime.now(timezone.utc))

    out_dir = Path(args.out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)
    (out_dir / "apps.json").write_text(
        json.dumps(source, indent=2, ensure_ascii=False) + "\n",
        encoding="utf-8",
    )

    channels = ", ".join(app["channel"] for app in source["apps"])
    print(f"apps.json: {len(source['apps'])} записей ({channels})")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())