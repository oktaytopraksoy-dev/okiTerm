# okiTerm — eksikler / unutulanlar

Format: `- [ ] iş — neden/nerede`. Bitince `[x]` yap, sürüm çıkınca temizle.
Kodda bilerek ertelenenler `ponytail:` yorumlarında (`/ponytail-debt` ile listelenir).

## Kritik
- [ ] Hiç commit yok — tüm proje untracked, kaybolursa geri dönüş yok
- [ ] Sekme kapatırken / ⌘Q'da claude çalışıyorsa onay yok — oturum sessizce ölüyor (`Tabs.close`, app terminate)
- [ ] Çökme sonrası `~/.okiterm/state` içinde eski sekmelerin `.json`/`.event` dosyaları kalıyor — açılışta temizlenmeli

## Eksik özellikler
- [ ] Sadece zsh entegrasyonu var — bash/fish kullanıcısında `claude` wrapper yok, panel boş kalır (`ClaudeBridge.install`)
- [ ] Sekmeler uygulama yeniden açılınca geri gelmiyor (klasörleriyle restore)
- [ ] Font büyüt/küçült (⌘+ / ⌘-) yok — `Theme.font` sabit 15pt
- [ ] Scrollback'te arama (⌘F) yok, ekranı temizle (⌘K) yok
- [ ] Model seçici global (`@AppStorage("model")`) ama sadece aktif sekmeye `/model` gönderiyor — sekmeler arası tutarsız
- [ ] Marketplace listesi bir kez yükleniyor (`lazy var market`) — yeni marketplace için yeniden başlatma gerekiyor
- [ ] Menü çubuğunda eylemler yok (Sekme/Claude menüsü) — kısayollar sadece keyDown monitor'da

## Dağıtım
- [ ] Uygulama ikonu yok
- [ ] Sürüm `build.sh` içinde sabit `0.1.0`
- [ ] Ad-hoc imza — başkasına vermek için Developer ID + notarization gerekli
- [ ] README yok (kurulum, `./build.sh run`, `~/.okiterm` yapısı)

## Temizlik / teknik borç
- [ ] `Skills.libraries` içinde kişisel yol sabit: `~/Desktop/boilerplate-1/.claude/skills`
- [ ] `statusline.log` debug izi hâlâ yazılıyor — iş bitti ise kaldır
- [ ] `Checks/main.swift` makineye bağlı (boilerplate kütüphanesi, >300 market plugin, caveman kurulu varsayıyor) ve `build.sh`'a bağlı değil
- [ ] UI metinleri Türkçe sabit — ileride lokalizasyon gerekirse `Localizable.strings`
