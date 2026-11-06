# Game API Integration

The Dart client reads game data from the LAN Nexus server's public REST API. Set
the server base URL to the selected server's origin, for example
`http://192.168.1.100:3000`.

## Endpoints

- `GET /api/v1/games?page=1&perPage=100` returns a page of games.
- `GET /api/v1/games/{id}` returns one game.

The list response is paginated:

```json
{
  "items": [
    {
      "id": "uuid",
      "steamAppId": "12345",
      "name": "Example Game",
      "description": "A game",
      "icon": "/uploads/games/icon.png",
      "archive": "/uploads/games/archives/game.zip",
      "type": "custom",
      "status": "available",
      "needsKey": false,
      "executable": "game.exe",
      "executables": ["game.exe"],
      "install": "return 'install command';",
      "uninstall": "return 'uninstall command';",
      "play": "return 'play command';",
      "stop": "return 'stop command';"
    }
  ],
  "meta": {
    "page": 1,
    "perPage": 100,
    "total": 1,
    "totalPages": 1
  }
}
```

Image and archive fields may be absolute URLs or server-relative paths. The
client resolves relative paths against the selected server's origin. The
resource uses camelCase names and returns scripts as `install`, `uninstall`,
`play`, and `stop`.

Game-list and game-detail reads are public and do not require a login. The
client loads every page and maps the server resource into its local `Game`
entity before applying local install paths and offline caching.

## Client/server features not yet integrated

- The server uses email/password login and HttpOnly session cookies; the client
  does not yet have a login flow or cookie-backed authenticated API client.
- License-key claiming requires an authenticated user and is not yet wired to
  the server's `/api/v1/games/{id}/keys/claim` endpoint.
- Game-session tracking, schedules, user/profile and avatar synchronization
  still need to be mapped to the server's current routes.
- The server's native `/ws` event stream requires a session cookie. Reverb has
  been removed from the client; authenticated real-time updates are not yet
  connected.
- The old dedicated-game-server start/readiness endpoint is not part of the
  new server API. Scripts that depend on `getOrStartServer` need a replacement
  server capability and client integration.
