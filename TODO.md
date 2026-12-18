# okiTerm — eksikler / unutulanlar

Format: `- [ ] iş — neden/nerede`. Bitince `[x]` yap, sürüm çıkınca temizle.
Kodda bilerek ertelenenler `ponytail:` yorumlarında (`/ponytail-debt` ile listelenir).

## Açık
- [ ] Developer ID imzası + notarization — başkasına dağıtmak için gerekli; Apple Developer hesabı ister (şu an ad-hoc imza)
- [ ] Elle test: kapatma/⌘Q onayı, sekme geri yükleme, ⌘+/⌘-/⌘0, ⌘F, ⌘K, Eylemler menüsü, sekme başına model
- [ ] fish entegrasyonu test edilmedi (makinede fish yok)
- [ ] Elle `/model x` yazılırsa sekmenin model seçicisi eski değeri gösterir
- [ ] UI metinleri Türkçe sabit — başka dil gerekirse `Localizable.strings` (şimdilik gerek yok)

## Bitti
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
