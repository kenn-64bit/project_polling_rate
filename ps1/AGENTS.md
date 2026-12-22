# ps1/: the PS1 look

Maps are exported meshes with baked vertex light (`maps/*.scn`, baked by `tools/bake_ps1_maps_cli.gd` from `meshes/`). Shaders `shaders/ps1_*`
are unshaded (vertex snap, affine warp, 15-bit dither, fog from shader globals); `PS1Settings` owns every global uniform.

- The look is **one fixed configuration**: no preset or per-effect toggles. The only variable is the internal tier (`standard` 240 px / 60 fps,
  `low` 160 px / 30 fps), chosen automatically. Spells draw in the HD overlay on `PS1Settings.SPELL_LAYER`.
- Constants from the approved prototype (camera (0,24,18.5) -> (0,0,-0.4) at 56 deg, duel spots, fog tables, wizard scales) are approved: do not re-tune.
- `ScrollTransition`: `go(path, title)`, `reload(title)`, `play(title, callable)`; `force = true` queues the latest request while busy. It must never
  stay `busy`: a watchdog and `cancel()` release it. Its page title text stays crisp above the pixelated paper.
- Do not edit the baked `.scn` by hand; re-bake from the meshes.
