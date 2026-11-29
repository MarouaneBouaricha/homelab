# Diagrams

Each diagram is an editable [Excalidraw](https://excalidraw.com) scene
(`*.excalidraw`) with a PNG export next to it, which is what the docs embed.

| Source | Shown in |
|---|---|
| [`architecture.excalidraw`](architecture.excalidraw) | [README](../../README.md), [architecture](../architecture.md) |
| [`flux-layers.excalidraw`](flux-layers.excalidraw) | [README](../../README.md), [architecture](../architecture.md) |
| [`bootstrap.excalidraw`](bootstrap.excalidraw) | [bootstrap](../bootstrap.md) |
| [`traffic.excalidraw`](traffic.excalidraw) | [networking](../networking.md) |

To change one:

1. Open the `.excalidraw` file at [excalidraw.com](https://excalidraw.com)
   (File > Open) or in VS Code with the Excalidraw extension, edit it and save
   it back to the same path.
2. Run `task diagrams`. It exports every scene to PNG (2x scale, white
   background) with Excalidraw's own renderer in headless Chrome
   ([`scripts/diagrams/export.mjs`](../../scripts/diagrams/export.mjs)), fully
   offline. Set `BROWSER_CHANNEL=msedge` to use Edge instead of Chrome.
3. Commit the `.excalidraw` and `.png` together.

Grey, dashed boxes are components that are parked (commented out with `MUTED`
in their kustomization); see [secrets.md](../secrets.md).
