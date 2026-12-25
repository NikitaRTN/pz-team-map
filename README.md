# Team Map — Project Zomboid (Build 42.23)

![Team Map](42/poster.png)

Real-time teammate tracking on the world map and minimap for **Project Zomboid Build 42** (`42.20+`, built and verified on `42.23.0`).

- **Steam Workshop:** https://steamcommunity.com/sharedfiles/filedetails/?id=3862320785
- **Mod ID:** `TeamMap`
- **Version:** `1.0.1`

---

## Features (EN)

- **Server-authoritative sync across the entire map** — works regardless of `MapRemotePlayerVisibility` and chunk streaming distance. The server reads `getOnlinePlayers()` and sends each player only their own teammates.
- **4 Sandbox visibility modes:**
  1. Faction only
  2. Safehouse only
  3. Faction & Safehouse *(default)*
  4. Everyone (small co-op servers without factions)
- **Crisp vector markers** — directional chevrons projected properly in both isometric and orthographic views (no external textures), smooth movement interpolation, vehicle direction derived from velocity, faction tag & color halo, optional dead marker.
- **Minimap edge pointers** — directional arrows with distance around the minimap border for off-screen teammates.
- **World map Team panel** — online teammate list with distance/status, LMB click-to-center (both on the list and directly on map markers), hover tooltip, and persistent client toggles saved to `TeamMap_client.ini`.
- **Full EN & RU localization** (B42 JSON format).

### Sandbox Options

| Option | Default | Description |
| --- | --- | --- |
| `TeamMap.TeamMode` | `3` | `1` Faction, `2` Safehouse, `3` Faction & Safehouse, `4` Everyone |
| `TeamMap.UpdateIntervalMs` | `1000` | Server broadcast interval in ms (`250`–`5000`) |
| `TeamMap.ShowInVehicle` | `true` | Show vehicle icon badge when a teammate is in a vehicle |
| `TeamMap.ShowDirection` | `true` | Draw facing/heading arrows |
| `TeamMap.ShowDistance` | `true` | Show distance in meters/kilometers |
| `TeamMap.ShowDeadTeammates` | `false` | Show dead teammates with a red `X` |
| `TeamMap.AllowMiniMapPointers` | `true` | Allow off-screen edge pointers on the minimap |
| `TeamMap.AdminsSeeAll` | `false` | Admins with `SeesInvisiblePlayers` see all players |

### Installation

- **Steam Workshop (recommended):** subscribe to [Team Map [B42.23]](https://steamcommunity.com/sharedfiles/filedetails/?id=3862320785) and enable `TeamMap` in your save/server config (`WorkshopItems=3862320785`, `Mods=TeamMap`).
- **Manual:** copy this folder into `%USERPROFILE%\Zomboid\mods\TeamMap\` (Windows) or `~/Zomboid/mods/TeamMap/` (Linux/macOS).

---

## Возможности (RU)

Мод показывает вашу команду на карте мира и миникарте в реальном времени (независимо от `MapRemotePlayerVisibility` и дальности прогрузки чанков):

- **Серверная синхронизация** — каждый игрок получает координаты только своей команды; невидимые игроки и админы скрыты (если не включена опция `AdminsSeeAll`).
- **4 режима песочницы:** только фракция, только убежище, фракция и убежище *(по умолчанию)*, все игроки (для кооператива с друзьями).
- **Информативные метки:** стрелки направления (работают в изометрии и ортографии), плавная интерполяция, значок транспорта, тег и цвет фракции, тултип при наведении, центрирование камеры по ЛКМ.
- **Указатели по краям миникарты** с дистанцией для союзников за пределами обзора.
- **Панель «Команда (N)»** на карте мира с личными переключателями (сохраняются в `TeamMap_client.ini`).
- **Полный перевод EN / RU.**

---

## Changelog

### 1.0.1
- Fixed oversized checkboxes in the Team panel (`ISTickBox` row height / `boxSize`).
- Replaced unsupported `·` separator with `-` to fix `?` glyph in Cyrillic font.
- Increased nameplate/tooltip/minimap label padding so text never overflows.
- Updated `poster.png`, `icon.png`, and Workshop `preview.png`.

### 1.0.0
- Initial release for Project Zomboid Build 42.23.0.

---

## License / Лицензия

**All Rights Reserved** — see [LICENSE](LICENSE).

This is **not** MIT or open-source software. You may use the mod for playing and on servers (pointing players to the official Steam Workshop page), but **re-uploading, redistributing, modifying, or publishing derivative versions without explicit written permission from NikitaRTN (RiseShield) is prohibited.**

**Все права защищены** — см. [LICENSE](LICENSE). Это **не** MIT-лицензия. Разрешено только личное использование в игре и запуск на серверах со ссылкой на официальную страницу в Steam Workshop. **Перезалив, распространение, изменение кода или публикация производных версий без письменного разрешения автора запрещены.**
