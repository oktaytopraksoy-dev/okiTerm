# okiTerm — eksikler / unutulanlar

Format: `- [ ] iş — neden/nerede`. Bitince `[x]` yap, sürüm çıkınca temizle.
Kodda bilerek ertelenenler `ponytail:` yorumlarında (`/ponytail-debt` ile listelenir).

## Açık

- [ ] Elle test: ayarlar > göz > stil — 26 Naruto gözü, ◂ ▸ ile gez, canlı önizleme; tıklayınca göz kırpar, sharingan türleri döner; seçim yeniden açılışta kalır (`EyeStyle.swift`)

### Dış inceleme (2026-12-22, senior dev)
- [x] README: Swift 6.2 / Xcode 26; `Package.swift` da 6.2 istiyor, eski Xcode net hata verir. SwiftTerm 1.18'e inmek denendi: ayrıca Metal paketi istiyor
- [x] `Greg.swift` tip yazılıp bölündü (hata bizde hiç çıkmıyordu, eski derleyicide denenmedi)
- [x] npm/nvm ile kurulan CLI'lar: süreç adı + node betiği; PATH kullanıcının kabuğundan
- [x] Model listesi CLI'dan geliyor (gemini: takma adlar)
- [x] FSEvents (`Watch.swift`); ön plandaki süreç ve açık tutulan oturum dosyası hâlâ 1 sn'de bir
- [x] Açık temalar: okiTerm Light, GitHub Light, Solarized Light, Catppuccin Latte
- [x] CLI adapter: claude, codex, opencode, gemini, pi (`Agents.swift`)
- [x] `build.sh dmg`, `install.sh`, GitHub Actions dosyası (yerelde denendi)
- [ ] CI'ı GitHub'da çalıştır, `v0.2.0` tag'i ile ilk DMG'yi yayınla; `install.sh` ondan sonra çalışır
- [ ] Homebrew cask: notarization'dan sonra (şimdi Gatekeeper engeller; Developer ID gerekir)
- [ ] Elle test: gerçek codex, opencode, gemini, pi ile başlat / durum / bildirim / ⌘Q sonrası geri açma (codex sahte programla denendi; gemini ve pi sadece dokümandaki biçimle)
- [ ] Elle test: açık temada ayarlar, diff, onay kutusu, ⌘F; claude içinde `/theme` ile açık tema seçilmeli
- [ ] Codex/opencode/gemini/pi "onay bekliyor" durumu yok: oturum dosyalarında yazmıyor
