# Kitchen Curator

Local-first recipe collection and cooking companion for macOS.

## Initial version (v0.1.0)

- Save and edit recipes with ingredients and instructions
- Search the recipe library
- Build shopping lists
- Store recipes locally using SQLite
- Desktop interface foundation for Intel and Apple Silicon Macs

## iPhone and iPad playlist preview

The iOS prototype targets iOS 17 and later. In **Playlists**, save a public YouTube playlist URL, open its row, and enter a [YouTube Data API v3 key](https://developers.google.com/youtube/v3/getting-started) to preview its videos. You can open the original video or select several and share/copy their links. The preview reads up to 500 playlist items; it does not save the key or preview metadata, download videos, parse recipes, or accept CSV search links. Restrict your key to YouTube Data API v3 and do not commit or share it.

The iOS GitHub Actions workflow builds for the simulator and exercises the YouTube request and pagination with mock responses. No live API key is needed for the tests.

## Planned next features

- Import recipes from cooking-video descriptions, captions, and recipe pages
- Review extracted quantities and steps before saving
- Meal suggestions and weekly planning
- Consolidated shopping lists and pantry inventory

## Development status

**Early prototype.** macOS installer builds and runtime tests are not yet verified. The initial source archive must be imported into this repository before automated builds can run.

Kitchen Curator is a separate project from Music Video Curator. Do not commit personal recipes, API credentials, or local database files.
