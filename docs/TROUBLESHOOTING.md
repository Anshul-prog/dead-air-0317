# DEAD AIR: 03:17 - Troubleshooting

Online play needs two things: the **lobby service** (HTTP, default
`http://127.0.0.1:8317`) that hands out invitation codes and join tickets, and a
**game server** (UDP, ports 24500-24599) that the lobby service starts for each
team. Solo Practice needs neither - it starts a private server on your own PC.

## "Cannot reach the lobby service at ..."

The game could not open an HTTP connection to the lobby service.

1. Is it running? On the machine that hosts it: `backend\run_dev.ps1` (Windows) or
   `backend/run_dev.sh`. Open `http://<address>:8317/health` in a browser - it must
   answer `{"status":"ok",...}`.
2. Is the address right? Main menu > Play Online > **Advanced** > *Lobby service*.
   Leave it empty for the default `http://127.0.0.1:8317` (same PC). For another
   machine enter `http://<its address>:8317`. It must start with `http://` or `https://`.
3. Firewall on the host: allow inbound **TCP 8317**.
4. "did not answer in time": the service is reachable but overloaded or still
   starting a game server. Try again after a few seconds.

Solo Practice keeps working while the lobby service is unavailable.

## "No lobby with that code" / "That session has ended"

* Codes have exactly 6 characters from `ABCDEFGHJKMNPQRSTUVWXYZ23456789` - there is
  no `0`, `1`, `I`, `L` or `O`. Case does not matter; pasting works.
* A code belongs to one lobby service. Everyone must use the same *Lobby service*
  address.
* A lobby closes when it has been empty for about 5 minutes, and a session ends
  when the match is over or its server stops. Ask the owner for a new lobby.

## "That lobby is full" / "That match is already in progress"

* A team is at most 4 players. A slot is freed when someone leaves the lobby.
* Once the mission has started, only the players who were in it can come back
  (see *Rejoin* below). Everyone else must wait for the next lobby.

## "Too many requests"

The lobby service limits how often one address may create or join lobbies (10 per
minute by default). Wait for the time shown and try again. Hosts running several
test clients from one PC can raise `DEADAIR_RATE_STRICT` / `DEADAIR_RATE_GENERAL`
(see `backend/README.md`).

## "No game server is available right now"

The lobby service could not start a game server: every port in its range is in
use, or the Godot binary / project path in its configuration is wrong. On the
host check `backend/logs/` and the service's console; see `docs/SERVER_ADMIN.md`.

## The lobby was found but "Could not reach the game server"

The HTTP part worked; the UDP connection to the game server did not.

* Firewall / router on the host: allow inbound **UDP 24500-24599** (one port per
  running session) and forward that range if the host is behind a router.
* The host must advertise an address the players can reach: `DEADAIR_PUBLIC_HOST`
  in the lobby service configuration (the default `127.0.0.1` only works for
  players on the same PC).
* Tickets are valid for 60 seconds. If connecting took longer, simply try again -
  joining the same code gives a fresh ticket.
* "Authentication failed: ..." means the game server refused the ticket: the
  lobby service and the game server do not share the same `DEADAIR_TICKET_SECRET`,
  or the PC clock is wrong by more than a minute.
* "Version mismatch": all players and the server need the same game version.

## Dropped out of a match

If the connection is lost during a mission your character stays in the facility
for 2 minutes. Back in the main menu choose **Rejoin Last Session**: the game asks
the lobby service for a new ticket and puts you back in your slot with your
inventory. After the 2 minutes the slot is released and you cannot return to that
match. *Rejoin Last Session* is only shown while the game is still running. Guest
identities do not survive a restart of the game: after a restart you are a new
player to the lobby service and a match that has already begun will refuse you.

## Direct connect (LAN / development)

Play Online > Advanced > *Direct connect* joins `host:port` without the lobby
service. It only works with a server started with `--no-auth`, which by default
listens on the local machine only (add `--lan` to accept other PCs). It is meant
for development; there is no authentication.

## Solo Practice does not start ("Could not start the local game server" / "Could not reach the game server")

* Solo starts a second copy of the game as a hidden local server on a UDP port
  between 24600 and 24979 on `127.0.0.1` and retries for about 35 seconds. Security
  software that blocks the game from starting itself or from using loopback UDP
  causes this - allow the game executable.
* Try again: the port is chosen at random each time.
* A corrupt save can stop *Continue Solo*; use *Solo Practice* (new run) or remove
  the files in the `saves` folder (below).

## Display or audio problems

* Black or wrong-size window: delete `settings.cfg` (below) to reset video
  settings, or start windowed with `--windowed --resolution 1280x720`.
* No sound: check Settings > Audio (Master) and the Windows output device. All
  audio is generated at start-up; the first launch takes a moment longer.
* Low frame rate: Settings > Video > Graphics quality *Low*, and a lower
  resolution (in fullscreen modes it lowers the 3D render scale).

## Where files live

Game data folder ("user data dir") named **DeadAir0317**:

| OS | Path |
|---|---|
| Windows | `%APPDATA%\DeadAir0317\` |
| Linux | `~/.local/share/DeadAir0317/` |
| macOS | `~/Library/Application Support/DeadAir0317/` |

| What | Where |
|---|---|
| Settings | `settings.cfg` |
| Saves / checkpoints | `saves/` |
| Game log (client and solo server) | `logs/godot.log` (previous runs are kept next to it) |
| Lobby service log | its console; game servers it started: `backend/logs/<session id>.log` |

When reporting a problem include `logs/godot.log` and, for online problems, the
invitation code and the time it happened.
