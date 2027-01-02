# Yerel web pilotu

Chrome, Node.js, Flutter, Firebase CLI ve emülatörlerin desteklediği Java sürümü gerekir. Depo kökünden PowerShell ile çalıştır. Java PATH üzerinde olmalı.

```powershell
npm install --prefix ../elver-pilot-tools --ignore-scripts --no-fund --no-audit playwright-core@1.55.1
$env:NODE_PATH=(Resolve-Path ../elver-pilot-tools/node_modules).Path
flutter build web --target test/pilot_web.dart --output build/pilot --release --no-pub --no-wasm-dry-run
if ($LASTEXITCODE -eq 0) {
  firebase emulators:exec --project demo-elver --only auth,firestore "node scripts/browser_pilot.mjs"
}
```

Pilot derlemesi yalnızca 127.0.0.1 üzerinde çalışır. Yerel test köprüsünü içerir. Hosting için yalnızca normal uygulama girişinden üretilen `build/web` kullanılmalı. Ekran görüntüleri `build/pilot` altında kalır. Emülatör uyarısı alt çubuğu kısmen kapatabilir.

## Kapsam

- Ayrı Chrome profillerinde EN 1340, TR 390, DE 350 koyu, NL 375 koyu ve %135 yazı. Davet sayfasının genişliği, klavyeyle dil değişimi ve odak, uygulamaya geçiş, ref parametresi ve tarayıcı dilinden farklı seçilen dilin uygulamaya aktarılması kontrol edilir. Ek bağlantı denetimleri için `node test/invite_landing.cjs` çalıştır.
- İlan, başvuru, seçim, buluşma, tamamlama, karşılıklı değerlendirme, kapalı arşivde yazma engeli ve onayla yeniden açma.
- Bir ilan sahibi aynı anda iki adayı seçtiğinde son yerin yalnızca bir kişiye verilmesi ve katılımcıların başvuru durumlarıyla eşleşmesi.
- Grup iptali, süre sonu, ağ kesintisinde özel ilanı gizleme ve üyelik kaybından sonra eski bağlantıyı reddetme.
- İkinci sekmede engelleme, ilk sekmede eski ilan ve bildirim hedefinin kapanması, iki yönde mesaj yazma reddi, engeli kaldırma ve karşı taraftan engelleme. Herkese açık ilan sunucuda herkese açık kalır. Engelleyen hesabın arayüzü ilanı gizler. Karşı tarafın engel listesi okunmaz.
- Flutter testleri açık sohbetin kilitlenmesini, taslağı koruyarak geri dönüşü, ilan detayını, klavyeyle dil seçimini, önizlemeden geri dönüşü, Ctrl+Enter ile gönderme hatasında metnin korunmasını ve arşiv onayından Escape ile vazgeçmeyi denetler.

Davet geçişinden sonra iş akışları uygulamanın gerçek veri katmanını kullanır. Kimlikler yerel Auth emülatöründedir. Türkçe profilde iki sekme aynı geçici emülatör hesabına giriş yapar. Diğer profiller anonimdir. Her düğmeye tıklanan bir kullanıcı testi veya canlı hesap doğrulaması yapılmaz.

## Çevrimdışı açılış

Normal web derlemesini oluşturduktan sonra yukarıdaki Playwright bağımlılığı ve NODE_PATH ile `node scripts/offline_pilot.mjs` çalıştır. Yerel Chrome testi, derlenmiş HTML ile servis çalışanını kullanır. Flutter başlangıcını denetlenebilir bir ilk kare sinyaliyle değiştirir. Firebase hesabı açmaz. Ekranlar `build/offline-pilot` altındadır.

Tarayıcı önceden çevrimiçiyken servis çalışanı yüklenmiş olmalı. Çevrimdışı destek, davet sayfası ve yeniden deneme ekranını kapsar. İlan veya mesaj verileri bu önbelleğe alınmaz. Sorgu parametreleri tarayıcı adresinde kalır, servis çalışanı bunları önbellek anahtarı olarak saklamaz. Tarayıcı geçmişi ayrıca yönetilir.

## İzinli hesaplarla kalan kontrol

Test sitesinde ayrı profillerde iki test hesabıyla davetten başlayıp aynı akışı arayüzden tekrarla. Kayıt, e-posta doğrulaması, bağlantıdan dönüş, klavye odağı ve alt menü erişimini kontrol et. İlanları test olarak işaretle ve deneme sonunda kapat. Sürüm, tarayıcı, genişlik ve sonucu kaydet. Hesap bilgilerini ve kişisel verileri kayda ekleme.
