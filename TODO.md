# okiTerm — eksikler / unutulanlar

Format: `- [ ] iş — neden/nerede`. Bitince `[x]` yap, sürüm çıkınca temizle.
Kodda bilerek ertelenenler `ponytail:` yorumlarında (`/ponytail-debt` ile listelenir).

## Açık

- [x] (2026-12-23) ⌘A sonrası ⌫ / yazma tüm girişi siler (terminal, Claude'un çok satırlı kutusu, todo, panel araması); başlık şeridine çift tıklama; model menüsü esc ve dışarı tıklamayla kapanır
- [ ] Elle bak (v0.3.1): Claude kutusunda ⌘A + ⌫ (tuş dizisi gerçek `claude`'da, seçim yalnız zsh'de denendi)
- [ ] ⌘A kabukta tek satır seçer; alta taşan komutta yalnız imlecin satırı boyanır (⌫ yine hepsini siler)
- [ ] Fikir (v0.4): haftalık leaderboard — önce yerel XP / seviye / seri / rozet kutusu, sonra isteğe bağlı çevrimiçi sıralama (sunucu + GitHub girişi gerekir). Karar bekliyor
- [x] (2026-12-23) `layoutThumbs` her çıktıda tüm satırlarda `[Image #N]` arıyordu; `[` içermeyen satır artık atlanıyor (`Drop.swift`)
- [ ] Elle test: yeni derlemede `[Image #N]` kareleri hâlâ görünüyor mu, yoğun çıktıda CPU düştü mü (önce: %21-29)
- [ ] Karar: Rust'a geçiş. Öneri: geçme (kodun ~%89'u macOS arayüzüne bağlı). Skill `.claude/skills/rust-anything`'de, commit'lenmedi; vazgeçilirse klasörü sil. Rust ve CLI kurulu değil

- [ ] Elle test: ayarlar > göz > stil — 26 Naruto gözü, ◂ ▸ ile gez, canlı önizleme; tıklayınca göz kırpar, sharingan türleri döner; seçim yeniden açılışta kalır (`EyeStyle.swift`)

- [ ] Elle test: claude karakteri — ayarlar > claude karakteri > ◂ ▸; giriş kutusunun üstünde sağda, gözler fareyi izler; altına yazı girince soluklaşır, onay sorusunda ve yukarı kaydırınca gizlenir; ⌘G ile dar bölmede küçülür (`Buddy.swift`, `inputBoxTop`)
- [ ] Elle test: karaktere tıkla → 2 sn alev (rengi karaktere göre), tekrar tıkla → baştan; soluksa tıklama yazıya gider; ayarlardaki önizlemede de çalışır; açık temada görünüyor mu (`BuddyView.ignite`)
- [x] (2026-12-22) `[Image #N]` kareleri satır sonuna doğru kayıyordu: hücre genişliği piksele yuvarlanmıyordu (`Drop.swift` cellSize)

### Eklentiler (2026-12-23)
- [x] README: demo GIF, ekran görüntüleri (`docs/`), kendi karakterini ekleme
- [x] README görüntüleri yenilendi (2026-12-23): sahte `$HOME`, canlandırılmış claude oturumu, özgün örnek karakter
- [ ] Masaüstündeki eski ham tanıtım kayıtlarını paylaşma, örnek hesapla çekilmedi
- [ ] Karakter, claude açıldıktan sonra ekrana yeni bir şey yazılana kadar görünmüyor: `claudeActive` değişince `placeBuddy` çağrılmıyor (`Drop.swift`); gerçek claude'da denenmedi
- [x] Derlemesiz kutu ve tema: `~/.okiterm/boxes`, `~/.okiterm/themes` (`Extensions.swift`); izole kopyada denendi
- [x] AI rehberi: `CLAUDE.md` = `AGENTS.md`, README "Make it yours"
- [ ] Elle test: `[ + yeni kutu yazdır ]` ile claude'a kutu yazdır, panelden aç/kapat, klavyeyle gez, yayın modunda gizleniyor mu

### Dış inceleme (2026-12-22, senior dev)
- [x] README: Swift 6.2 / Xcode 26; `Package.swift` da 6.2 istiyor, eski Xcode net hata verir. SwiftTerm 1.18'e inmek denendi: ayrıca Metal paketi istiyor
- [x] `Greg.swift` tip yazılıp bölündü (hata bizde hiç çıkmıyordu, eski derleyicide denenmedi)
- [x] npm/nvm ile kurulan CLI'lar: süreç adı + node betiği; PATH kullanıcının kabuğundan
- [x] Model listesi CLI'dan geliyor (gemini: takma adlar)
- [x] FSEvents (`Watch.swift`); ön plandaki süreç ve açık tutulan oturum dosyası hâlâ 1 sn'de bir
- [x] Açık temalar: okiTerm Light, GitHub Light, Solarized Light, Catppuccin Latte
- [x] CLI adapter: claude, codex, opencode, gemini, pi (`Agents.swift`)
- [x] `build.sh dmg`, `install.sh`, GitHub Actions dosyası (yerelde denendi)
- [x] CI GitHub'da geçti, `v0.2.0` yayında, `install.sh` gerçek adresten denendi
- [ ] Tag'le otomatik yayın hiç uçtan uca çalışmadı: GitHub iki kez Mac runner bulamadı, `v0.2.0` DMG'si yerelde derlenip elle yüklendi. Sonraki sürümde bak
- [ ] Homebrew cask: notarization'dan sonra (şimdi Gatekeeper engeller; Developer ID gerekir)
- [ ] Elle test: gerçek codex, opencode, gemini, pi ile başlat / durum / bildirim / ⌘Q sonrası geri açma (codex sahte programla denendi; gemini ve pi sadece dokümandaki biçimle)
- [ ] Elle test: açık temada ayarlar, diff, onay kutusu, ⌘F; claude içinde `/theme` ile açık tema seçilmeli
- [ ] Codex/opencode/gemini/pi "onay bekliyor" durumu yok: oturum dosyalarında yazmıyor
