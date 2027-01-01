# Todoist

Celadon can read which tasks the player completed. What they earn is in [coins.md](coins.md).

r[todoist.optional]
Without a token, the game works without Todoist and the app says nothing about it. Coins can still be spent.

r[todoist.names]
The names of tasks are never stored or logged.

r[todoist.own]
Only tasks that the player completed count, and not those that others complete in shared projects.

r[todoist.interval]
The server reads Todoist at its start, and again 5 minutes after each read.

r[todoist.offline]
A completion that reaches Todoist up to a week late still earns its coins, unless it is from before the first read that worked.

r[todoist.all-or-nothing]
If any part of a read fails, nothing of it is saved.

r[todoist.outage]
Completions from a time when Todoist couldn't be read or the server was down earn their coins at the next read that works, however long that was. This begins with the first read that worked.

r[todoist.failure]
A failed read never stops the game or the reads after it.

r[todoist.stale]
The server says that the sync has stopped working once the last read that worked is over an hour ago. If none ever worked, it does so 2 minutes after its start.

r[todoist.trouble]
The app tells on its settings page when Todoist was last read and whether that has stopped working, and nowhere else. [Why](../decisions/2026-12-30-sync-trouble-only-in-settings.md)
