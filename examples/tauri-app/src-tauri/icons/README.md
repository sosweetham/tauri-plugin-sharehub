# Icons

Binary icons are intentionally omitted from this example to keep the repo light.
`tauri.conf.json` references the standard icon set under this folder.

Generate them once from any square PNG before bundling (`tauri build`):

```sh
pnpm tauri icon path/to/app-icon.png
```

`tauri dev` runs fine without these files; they are only required to bundle a
release artifact.
