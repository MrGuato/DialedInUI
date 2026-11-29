# Changelog

## 0.1.1

- Undo is kept per character. Undoing on a character that never applied a
  layout no longer sends it to another character's old layout, and no
  longer leaves the first character's action bars stuck. The shared
  DialedInUI layout stays until the last character using it undoes.
- `/dialed remove` deletes a DialedInUI layout the addon has lost track of,
  for example after its saved data was reset. Login says when this has
  happened, and `/dialed status` and `/dialed undo` point to it.
- An undo point saved by 0.1.0 moves to the first character that logs in.
- The layout sketch in the picker draws its frames again. On the Forever
  client the dark screen behind them was drawn on top, so only the labels
  showed.

## 0.1.0

- Ten layouts: Center Stage, Classic 2004, Clean Slate, Healer Focus, Mirror
  Panels, Controller, Ultrawide, Questing, Battleground, Laptop.
- Layout picker with a sketch of each layout and the settings it changes.
- Applies through Edit Mode as an account layout named DialedInUI.
- Undo restores your previous layout, settings and action bars.
- `/dialed check` builds every layout against the running client.
- luacheck configuration, and a GitHub Actions check that runs luacheck and
  the test harness on every push.
