# HANDOFF — 2026-12-03

## Şu an nerede
`No Clothing Extended v3.0` (`PPSA38500 v01.002.001`) XML + ELF yamaları hazır; `Weather fix` ile `.bss` çakışması (`NPC_STATE`) giderildi.

## Son oturumda yapılanlar
- `NPC_STATE` adresi `0xe7c7f00` (`Weather fix 3.3` / `RQ_*` / `Ultrawide` / `FOV` ile çakışıyordu) -> `0xe7c7400` (`0xe7c7400..0xe7c74c7`, boş `.bss` aralığı) olarak değiştirildi (`nocloth-ext/gen_patches.py`).
- `./build.sh` ile `nocloth-ext/nocloth_patches.h`, `nocloth-ext/PPSA38500_nocloth_ext.xml`, `src/PPSA38500.xml`, `src/patches.h` ve `nocloth-ext/nocloth-ext.elf` yeniden üretildi.

## Doğrulama durumu
- Çalıştığı doğrulanan: 5 code cave boyut kontrolü geçti (`build.sh`), Capstone taraması ile `src/PPSA38500.xml` içinde `No clothing` (`0x0e7c7400/04/08`) ve `Weather fix` (`0x0e7c7f00/02`) arasında sıfır çakışma doğrulandı; PS5 `192.168.1.152:9021` `elfldr` erişimi doğrulandı (GTA VI kapalıydı).
- Test edilmedi / kullanıcı denemeli: Güncel `src/PPSA38500.xml` PS5'e kopyalanıp `Weather fix` + `No clothing` birlikte açıkken `R3 + D-pad Up` (NPC undress/restore) canlı oyun testi.

## Sıradaki adım
1. Güncel `src/PPSA38500.xml` dosyasını PS5'e kurup `Weather fix` aktifken `R3 + D-pad Up` ve `R3 + D-pad Down` testini yapmak.

## Açık sorular / kullanıcıdan beklenen
- Canlı XML testinde NPC undress + restore çökmeden çalışıyor mu?

## Dikkat
- `.bss` scratch haritası (`0xe7c6000..0xe7c7fff`): `0xe7c7400..0xe7c74ff` artık `NPC_STATE` (200 B) için ayrıldı; `0xe7c7f00..` Weather fix / RQ_* / Ultrawide / FOV tarafından kullanılıyor.
- `main` dalı `fork/main` (`soldsawn/VI-Patch`) remote'unu takip ediyor; `origin` upstream (`ZiZc3/VI-Patch`).

## Geçmiş
- 2026-12-03: NPC undress XML çökmesi (Weather fix `.bss` çakışması) `NPC_STATE=0xe7c7400` ile düzeltildi.
