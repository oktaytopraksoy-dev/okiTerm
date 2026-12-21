# okiTerm — eksikler / unutulanlar

Format: `- [ ] iş — neden/nerede`. Bitince `[x]` yap, sürüm çıkınca temizle.
Kodda bilerek ertelenenler `ponytail:` yorumlarında (`/ponytail-debt` ile listelenir).

## Açık
- [x] Ekran görüntüleri: ~/Desktop/okiTerm-screenshots (2026-12-21). GIF yok, istenirse çekilecek
- [x] (2026-12-21: sayaç 0.5 sn'de bir yenileniyor, sonradan gelen çıktı da sayılıyor) ⌘F sayacı: eşleşmeler boyalıyken "yok" yazıyor (arama kutusu sorgu dolu açılınca görüldü, elle de dene) (`FindBar.swift`)
- [x] (2026-12-21: PgUp/PgDn/Home/End/F1-F12 isimleri; diğer fonksiyon tuşları "key N") Ayarlar: "Yazıyı büyüt/küçült" kısayolu `⌘?` kutusu olarak çiziliyor (TR klavyede +/- karakteri fontta yok?) (`Keys.swift`)
- [x] GitHub repo + `v0.1.0` tag (2026-12-21, github.com/oktaytopraksoy-dev/okiTerm, sadece main)
- [ ] Yerel `backup-before-email-rewrite` dalını sil (eski gmail'li geçmiş, push edilmedi)
- [x] Elle test: ⌘F kutusu — yazınca canlı arama, ⏎/⇧⏎, [✓]Aa/.*/kelime, esc ve ⌘F ile kapanma, sayaç
- [x] Elle test: kayan imleç (shell'de ←/→, hızlı tekrar, ⌘+ sonrası). Ayarlar > imleç ile kapatılabiliyor (`SmoothCaret.swift`)
- [ ] Elle test: ekran görüntüsü küçük resmi, Finder dosyası ve tarayıcıdan resim sürükle-bırak (claude içinde `[Image #1]` görünmeli)
- [ ] Elle test: claude'da `[Image #N]` yerine küçük kare + `#N` görünüyor mu, scroll'da yerinde kalıyor mu; tıklayınca modal (esc/tık kapatır) (`Drop.swift`)
- [x] (2026-12-21: numara transcript'teki `imagePasteIds`'ten; gönderilmemiş ⌃V hâlâ kaydırır) `[Image #N]` eşleşmesi: ⌃V ile yapıştırılan resimler ve yeni claude oturumu numarayı kaydırır (`Drop.swift` ponytail notu)
- [ ] Elle test: imleç izi (kitty tarzı), ayarlar > imleç > "arkasında iz bıraksın" (`SmoothCaret.swift`)
- [ ] Elle test: ayarlar modalı (⌘, / araç çubuğu), esc ile kapanma, kısayol kaydı sırasında esc
- [ ] Elle test: limit %85 → uyarı → "Codex'e geç" → yeni sekmede oturum özeti + `codex` (`handoff.sh`)
- [x] (2026-12-21: aktif sekmenin hesabı, `pickAccount`) Codex'e devir: özet hep son Claude oturumundan (last.json), aktif sekmenin oturumu değil
- [x] Elle test (2026-12-21 geçti: ayrı `-93e51553` kaydı, 1. hesap ezilmedi): panel "2. hesap: giriş yap" → `CLAUDE_CONFIG_DIR=~/.claude-2 claude` login; Keychain'de 1. hesabın girişi ezilmiyor mu (`security dump-keychain | grep Claude`)
- [x] Elle test (2026-12-21 geçti): kullanım kutusunda "hesap <mail>" aktif hesabı gösteriyor; 2. hesaba geçince mail değişiyor, "diğer:" satırı karşı hesap
- [x] Elle test (2026-12-21 geçti, 1→2 ve 2→1; kullanım ilk yanıttan sonra görünüyor): limit %85 → "<2. hesap> ile devam et" → yeni sekmede aynı oturum tüm bağlamla (`switch.sh`); 2→1 dönüş
- [ ] Elle test: sol todo çekmecesi (⇧⌘T aç/geç/kapat, kayarak açılma), ekle (⏎ / doğrudan yaz), işaretle, ✕ sil, "bitti" katla
- [ ] Elle test: ayarlar ⌘, ile aç/kapat; ↑↓ gez, ⏎ ile kısayol kaydet, ⌫ kaldır
- [ ] Elle test: başlık çubuğu yok, üst bar TUI: pencere boş bar alanından sürüklenebiliyor mu, trafik ışıkları sekmelerle çakışıyor mu, tam ekranda soldaki boşluk
- [x] SidePanel'deki 2 NSAlert (skill çöpe taşı, plugin kur) de termConfirm'e geçirilebilir
- [ ] Developer ID imzası + notarization — başkasına dağıtmak için gerekli; Apple Developer hesabı ister (şu an ad-hoc imza)
- [ ] Elle test: kapatma/⌘Q onayı, sekme geri yükleme, ⌘+/⌘-/⌘0, ⌘F, ⌘K, Eylemler menüsü, sekme başına model
- [ ] fish entegrasyonu test edilmedi (makinede fish yok)
- [x] UI İngilizce/Türkçe: `L("tr", "en")` (`Lang.swift`), ayarlar > dil; varsayılan macOS dili
- [ ] Elle test: ayarlar > dil → English; panel, ayarlar, todo, ⌘F, menü çubuğu (Eylemler/Actions), %85 uyarısı ve bildirimler İngilizce mi; handoff/switch script mesajları bir sonraki açılışta
- [ ] Elle test: model listesi (TUI) — tıklama terminalin üstünde çalışıyor mu; dışarı tıklayınca kapanmıyor (sadece chip / esc)
- [ ] Elle test: kayan imleç geri geldi (yazarken süzülüyor), iz artık yarım hücre kaymıyor (`SmoothCaret.swift`)

- [ ] Elle test: ⌘F — tüm eşleşmeler sarı, geçerli olan turuncu; kapanınca seçim rengi eski mavi (`FindBar.swift`)
- [ ] Elle test: ⌘A sadece yazılan satırı seçiyor (shell `%`, claude `>`); çok satırlı girdi sadece imleç satırını seçer, yukarı kaydırılmışken yanlış satır (`okiTerm.swift` ponytail)
- [ ] Elle test: marketplace "ara…" / todo ekle satırına tıklayınca yazılabiliyor
- [ ] Elle test: model menüsünde effort (low…max) — claude çalışırken `/effort x` gönderiyor, değilse `--effort` ile başlatıyor; claude effort'u elle değişince çip güncellenmiyor

- [x] Review 2026-12-21: Codex devri 2. hesap oturumunda özet alamıyor — handoff.sh CLAUDE_CONFIG_DIR almıyor (`okiTerm.swift:278`)
- [x] Review: `resets_at` yoksa %85 uyarısı hiç çıkmıyor — codexOffered varsayılanı 0 (`okiTerm.swift:305`)
- [x] Review: ⌘F açıkken sekme değişince FindBar eski terminale bağlı kalıyor, renkler bozuluyor (`okiTerm.swift:577`)
- [x] Review: todo yazarken ok/Home/End/F tuşları görünmez U+F7xx karakterlerini TODO.md'ye yazıyor (`SidePanel.swift:256`)
- [x] (2026-12-21: mail mtime+boyutla önbellekte) Review: panel her saniye ~/.claude.json'u 2-3 kez ana thread'de parse ediyor (`SidePanel.swift:360`)
- [x] Review: ayarlar açıkken başka pencerelerin tuşları yutuluyor (NSOpenPanel, onay) (`okiTerm.swift:99`)
- [x] Review: zsh ↓ sarmalayıcısı kullanıcının `^[[B` bağlamasını eziyor (`ClaudeBridge.swift:147`)
- [x] Review: pencere sıfırlandıktan sonra da "limit yakın" kalıyor, resets_at geçmiş mi bakılmıyor (`ClaudeBridge.swift:232`)
- [x] Review: panel odaklıyken ⌘F → yazılanlar arama kutusuna değil panele gidiyor (`okiTerm.swift:99`)
- [x] (2026-12-21: panel aktif sekmenin hesabını gösterir, %85 uyarısı hesap başına) Review: iki hesap aynı anda çalışınca tek last.json → panel gidip geliyor, %85 uyarısı tekrar tekrar (`okiTerm.swift:222`)
- [x] Review: TR Q'da ⌘, ayarları açmıyor (keyCode 43 = ö); menü öğesinin kısayolu yok (`Keys.swift:133`)
- [x] Review: termConfirm NSPanel uygulama arka plandayken gizleniyor, modal kilitliyor — hidesOnDeactivate=false + activate (`Confirm.swift:10`)

- [ ] Elle test (2026-12-21 düzeltmeleri): ⌘F sayacı claude çıktısı gelirken doğru mu; ayarlarda PgUp/PgDn yazısı; ⌃V ile yapıştırılan resim gönderildikten sonra doğru küçük resim; iki hesap iki sekmede: panel sekmeye göre değişiyor, %85 uyarısı bir kez

## Bitti
- [x] Arama vurgusu belirgin, ⌘A girdi satırı, marketplace tıkla-yaz, effort seçimi
- [x] İmleç kayması: macOS katman anchor'ı (0,0), esneme şekli merkez sanıyordu; esneme kaldırıldı, kayma geri geldi
- [x] `[Image #N]` Preview penceresi yerine küçük kare + modal
- [x] Model seçici native menü yerine TUI liste
- [x] claude çalışırken `klasör` → seçilen klasörde yeni sekme, `claude` → yeni sekmede yeni claude
- [x] İmleç animasyonu görünmüyordu: SwiftTerm caret layer rengi `clear`, terminalin `caretColor`'ı kullanılıyor
- [x] ⌘F arama çubuğu panel tarzı TUI kutusu (`FindBar.swift`)
- [x] Marketplace aramasında tüm sonuçlar listeleniyor (boş aramada ilk 8)
- [x] Satırdaki resim kartı kaldırıldı; `[Image #N]` tıklanınca açılıyor
- [x] İmleç izi (cursor trail), ayarlardan aç/kapa
- [x] İmleç geçişi: kayma yerine esneyerek geçiş (animated text cursor transition)
- [x] Ayarlar kısayolla aç/kapat (⌘, yeniden atanabilir), ok tuşlarıyla gezinme
- [x] Todo sağ panelden sol çekmeceye taşındı, kısayolu var
- [x] Model seçici claude'un bildirdiği modele uyuyor (`/model x` elle yazılınca da)
- [x] Toolbar kaldırıldı, kontroller sekme çubuğunda `[metin]` düğmeler
- [x] Kayan (animasyonlu) imleç, ayarlardan aç/kapa
- [x] zsh: Tab ilk basışta seçilebilir liste; `cd ` + ↓ klasör listesini açar (`ClaudeBridge.swift`)
- [x] Ayarlar ayrı pencere değil, ana pencerede modal; esc kapatır
- [x] Panelde proje `TODO.md` kutusu: ekle / işaretle / sil (`Todo.swift`)
- [x] Sürükle-bırak: dosya/resim yolu prompt'a yapışır (`Drop.swift`)
- [x] İlk commit
- [x] claude çalışırken sekme kapatma / ⌘Q onayı
- [x] Açılışta eski `~/.okiterm/state` dosyalarını temizle
- [x] bash/fish için `claude` sarmalayıcısı
- [x] Sekmeleri yeniden açılışta klasörleriyle geri yükle
- [x] Font büyüt/küçült/sıfırla (TR Q: ⌘* / ⌘- / ⌘0)
- [x] Kısayollar aktif klavye düzeninin tuşlarıyla gösteriliyor
- [x] ⌘F arama, ⌘K ekranı temizle
- [x] Model sekme başına
- [x] Marketplace listesi panel odaklanınca yenileniyor
- [x] Eylemler menüsü
- [x] Uygulama ikonu, git tag'inden sürüm
- [x] README
- [x] Skill kütüphaneleri `~/.okiterm/libraries.txt`'den
- [x] Checks kendi sahte HOME'unda, `build.sh` her build'de çalıştırıyor
- [x] `statusline.log` debug izi kaldırıldı
- [x] Üst bar butonları belirgin hale getirildi (çerçeveli chip)
- [x] Üst barda aktif sekmenin klasörü gösteriliyor
