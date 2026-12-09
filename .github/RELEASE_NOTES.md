# Mining Sim v1.0.0 — Initial Release

**Mining Sim** is a 2D mining and resource-management simulation game built with **Godot Engine** and backed by a **Python** data validation, asset generation, and Monte Carlo economy balancing pipeline.

---

## English

### Highlights & Features
- **Core Mining & Refining Loop:** Mine coal, copper, iron, and gold across multi-tier underground floors (Floors 1–3), smelt ores into refined bars using surface furnaces/smelters, and manage daily stamina and in-game time.
- **Dynamic Supply & Demand Economy (`EconomyManager`):** Market prices react to player sales volume and recover gradually toward base prices each day.
- **Off-Screen Machine Processing (`TimeManager` & `ProcessorComponent`):** Furnaces and smelters continue tracking elapsed in-game minutes accurately while the player explores underground mine floors.
- **Pickaxe Upgrade Progression:** Upgrade from **Rusty Pickaxe** through **Copper**, **Iron**, and **Gold Pickaxe** tiers to increase mining power and reduce stamina consumption on deeper floors.
- **Procedural 2D Pixel Art Sprites:** Custom sprite sheets generated via Python (`NumPy` + `Pillow`) with animated miner walk cycles, mineral vein variants, and flickering furnace flames.
- **Save & Load System (`SaveManager`):** Full state persistence (`F5` Quick Save / `F9` Quick Load) covering clock, market prices, player stamina/inventory, tool tier, active furnaces, and mine floor state.
- **Python Data & Simulation Pipeline (`python_tools/`):**
  - Strict schema validation (`Pydantic`) exporting `items_db.json`, `recipes_db.json`, and `tool_tiers_db.json`.
  - Multi-day Monte Carlo economy simulator (`NumPy` + `Pandas`) and automated `pytest` verification suite.

### Controls
- **Move:** `W` `A` `S` `D` / Arrow Keys
- **Interact (Mine / Smelt / Market / Bed):** `E` or `Space`
- **Quick Save / Quick Load:** `F5` / `F9`

### Installation (Windows x64)
1. Download `MiningSim_v1.0.0_Windows_x64.zip` from the **Assets** section below.
2. Extract the archive to a folder of your choice.
3. Run `MiningSim_Windows_x64.exe`.

---

## Bahasa Melayu

### Ciri Utama
- **Gelung Perlombongan & Peleburan:** Lombong arang batu, kuprum, besi, dan emas merentasi lombong bawah tanah bertingkat (Tingkat 1–3), leburkan bijih menjadi jongkong di relau permukaan, serta urus stamina dan masa harian.
- **Ekonomi Penawaran & Permintaan Dinamik (`EconomyManager`):** Harga pasaran berubah mengikut jumlah jualan pemain dan pulih secara beransur-ansur ke arah harga asas setiap hari.
- **Pemprosesan Mesin Latar Belakang (`TimeManager` & `ProcessorComponent`):** Relau terus mengira masa peleburan yang berlalu walaupun pemain berada di tingkat lombong bawah tanah.
- **Sistem Naik Taraf Beliung:** Naik taraf daripada **Rusty Pickaxe** ke **Copper**, **Iron**, dan **Gold Pickaxe** untuk meningkatkan kuasa perlombongan serta mengurangkan penggunaan stamina di tingkat lebih dalam.
- **Aset Sprite Pixel Art 2D:** *Sprite sheet* dijana secara automatik menggunakan Python (`NumPy` + `Pillow`) lengkap dengan animasi pergerakan pelombong, variasi urat bijih, dan nyalaan api relau.
- **Sistem Simpan & Muat (`SaveManager`):** Simpanan penuh status permainan (`F5` Simpan Pantas / `F9` Muat Pantas) merangkumi jam, harga pasaran, inventori, tahap beliung, relau aktif, dan status lombong.
- **Pipeline Data & Simulasi Python (`python_tools/`):**
  - Validasi skema ketat (`Pydantic`) yang mengeksport `items_db.json`, `recipes_db.json`, dan `tool_tiers_db.json`.
  - Simulator ekonomi Monte Carlo (`NumPy` + `Pandas`) serta ujian automatik `pytest`.

### Kawalan Permainan
- **Bergerak:** `W` `A` `S` `D` / Kekunci Anak Panah
- **Berinteraksi (Lombong / Relau / Pasaran / Katil):** `E` atau `Space`
- **Simpan Pantas / Muat Pantas:** `F5` / `F9`

### Cara Pemasangan (Windows x64)
1. Muat turun `MiningSim_v1.0.0_Windows_x64.zip` pada bahagian **Assets** di bawah.
2. Ekstrak fail `.zip` tersebut ke mana-mana folder pilihan anda.
3. Jalankan `MiningSim_Windows_x64.exe`.
