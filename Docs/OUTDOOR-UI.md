# RunScape Outdoor UI

30 Ekim 2026. Sıcak açık zemin, orman yeşili ve kil turuncusu üzerine kurulu native SwiftUI tasarımı. Sistem koyu görünümünü de destekler. Üçüncü taraf bağımlılık eklenmedi; yükseklik grafiği Apple Charts kullanır.

## Ortak bileşenler

`Apps/RunScapeAR/RunScapeAR/DesignSystem/` altında:

- `TrailTheme`: uyarlanabilir renkler.
- `TrailButtonStyle`, `TrailCardButtonStyle`: basılma geri bildirimi; Reduce Motion desteği.
- `TrailBrand`, `TrailBadge`, `TrailMetric`, `TrailSectionHeading`: ortak görsel hiyerarşi.
- `TrailContours`: dekoratif topoğrafya; gerçek rota geometrisi olarak sunulmaz.
- `TrailStateView`, `TrailLoadingView`: boş, hata ve yükleme durumları.

## Ekranlar

- Giriş: topoğrafik illüstrasyon, hesap bağlama, yükleme/hata geri bildirimi.
- Rota kütüphanesi: gerçek verili kartlar, ada göre arama, mesafe/eğim/isim sıralaması, yenileme ve hesap menüsü.
- Detay: etkileşimli 3D önizleme, kamera sıfırlama, rota metrikleri, gerçek stream verisinden yükseklik profili ve eğim açıklaması.
- AR: yüzey tarama ve yerleştirme yönlendirmeleri, yeniden konumlandırma; desteklenmeyen cihaz için açıklama.

## Görsel doğrulama

Debug iPhone simülatöründe giriş, kütüphane ve detay ekranları görüntülendi. Kütüphane ayrıca koyu tema ve accessibility-large yazı boyutunda incelendi. Ekran görüntüleri `Screenshots/OutdoorUI/` altında; örnek veriler kullanır.

Son iOS Simulator derlemesi başarılı. SwiftFormat 103 dosyada değişiklik istemedi; SwiftLint strict 0 ihlal; `git diff --check` başarılı.

Gerçek Strava hesabıyla uçtan uca giriş, bütün dokunma akışlarının UI otomasyonu ve fiziksel cihazda AR bu tasarım turunda test edilmedi.

## Önizleme

Debug derlemelerde Xcode launch arguments üzerinden:

- `--preview-login`
- `--preview-library`
- `--preview-detail`

Bu seçenekler örnek veriyle görsel inceleme içindir; Release derlemesinde bulunmaz. Normal uygulama akışı Strava hesabındaki gerçek verileri kullanmaya devam eder.

## Uygulamaya entegrasyon

Tasarım normal uygulama akışına entegredir; yalnızca önizleme değildir. Release iOS Simulator derlemesi de başarıyla doğrulandı. `DesignPreviewScreen` Release dışında tutulur; normal açılış kayıtlı oturum veya yapılandırılmış geliştirme token'ına göre giriş/rota ekranını gösterir.

Gerçek OAuth bağlantısı için `STRAVA_CLIENT_ID` ve erişilebilir `OAUTH_BROKER_URL` yapılandırılmalıdır. Xcode şemasındaki geliştirme token'ı ile çalışma yolu ayrıca korunur. Bu değerler belgede veya ekran görüntülerinde yayımlanmaz.

Release uygulaması simülatöre kuruldu ve hiçbir önizleme argümanı olmadan başlatıldı. Normal giriş ekranı görüntüden doğrulandı (`Screenshots/OutdoorUI/release-login.png`). Canlı Strava bağlantısı bu kontrolde kullanılmadı.

## İlk açılış ve Strava girişi

- Yeni kullanıcı ilk açılışta iki adımlı tanıtım görür: 3D rota keşfi ve AR yerleştirme.
- İleri, geri, adım seçimi ve atlama desteklenir. Son adım veya atlama kullanıcıyı giriş ekranına götürür; hesapsız rota erişimi sağlamaz.
- Tamamlanma `@AppStorage("hasCompletedOnboarding")` ile saklanır. Sonraki açılışlarda tanıtım tekrarlanmaz.
- Mevcut oturumu veya geliştirme token'ı olan kullanıcı doğrudan rotalara gider; onboarding tamamlandı olarak işaretlenir.
- Giriş ekranındaki “New here? See how it works” tanıtımı tekrar açar. Bu tekrar gösterim kalıcı ilk açılış durumunu değiştirmez.
- “Connect with Strava” mevcut OAuth akışını çalıştırır. Bekleme, iptal ve hata durumları korunur; client ID eksikse tarayıcı açılmadan anlaşılır hata gösterilir.
- Tanıtım ve giriş ekranları kamera/konum izni istemez. Kamera yalnızca AR açılırken istenir.
- Debug için `--preview-onboarding`, tamamlanınca örnek giriş ekranına geçen bağımsız bir önizleme sağlar; ilk açılış tercihini değiştirmez.

Doğrulama: iOS Simulator Debug derlemesi başarılı; SwiftLint strict 104 dosyada 0 ihlal; `git diff --check` başarılı. Gerçek Strava hesabıyla OAuth girişi henüz doğrulanmadı; broker/client ID yapılandırması ayrı adım olarak kalır.

### Strava `client_id invalid` hatası

Bu yanıt, Strava uygulama kimliğinin geçersiz olduğunu gösterir. Access token, sporcu ID'si ve client secret, Client ID yerine kullanılamaz.

Xcode → RunScapeAR target → Build Settings → User-Defined altında, Debug ve Release için:

- `STRAVA_CLIENT_ID`: Strava API uygulama ayarlarındaki gerçek sayısal Client ID.
- `OAUTH_BROKER_URL`: iPhone'dan erişilebilen broker adresi; dağıtım için HTTPS.

Bu iki değer Info.plist'e aktarılır ve uygulama Xcode olmadan açıldığında da okunur. Scheme environment değerleri geliştirme sırasında bunları geçersiz kılabilir. Değişiklikten sonra uygulama yeniden derlenip telefona kurulmalıdır. Client secret yalnızca broker'ın sunucu ortamında kalmalıdır.

`http://localhost:3000` fiziksel iPhone üzerinde Mac'i göstermez. Yerel geliştirmede Mac'in erişilebilir ağ adresi veya bir HTTPS geliştirme sunucusu gerekir. Mevcut callback URI `runscapear://oauth/callback`; `runscapear` URL scheme uygulamada kayıtlıdır. Strava uygulamasının callback ayarları bu URI ile uyumlu olmalıdır.

Sayısal biçim kontrolü, ID'nin Strava'da gerçekten kayıtlı olduğunu doğrulamaz. Gerçek Client ID ve çalışan broker olmadan uçtan uca giriş tamamlanamaz.

## Bağlantı geçişi düzeltmesi — 31 Ekim 2026

Kütüphane yüklemeleri artık istek kimliği taşır. Strava bağlantısı değişince önceki istek geçersiz kılınır ve yeni yükleme hemen başlayabilir. Eski istek sonuçları veya hataları yeni listeye yazılamaz; eski isteğin tamamlanması yeni yüklemenin göstergesini kapatmaz. İptal edilen istekler de sonuç yayımlamaz. Tüm kaynakların sonucu, güncellik kontrolünden sonra birlikte uygulanır.

Gerçek view model kaynaklarını derleyen kök SwiftPM kontrol paketi eklendi. `swift test` ile bağlantı kesilmesi için iki tamamlanma sırası, yeniden bağlantı ve iptal senaryoları çalıştırılır. Bu kontrol CI'a ve test kaynakları format/lint kapsamına eklendi.

Mevcut yerel `.env` ile OAuth broker başlatıldı; yapılandırılmış `http://Merts-MacBook-Pro.local:3000/health` adresi HTTP 200 ve `{"status":"ok"}` yanıtıyla doğrulandı. Bu kontrol yalnızca servisin erişilebilirliğini doğrular; gerçek Strava yetkilendirme/token değişimini doğrulamaz. Telefon aynı yerel ağa bağlı olmalı ve uygulamaya Yerel Ağ erişimi vermelidir. Mac veya servis kapatılırsa broker'ın yeniden başlatılması gerekir (`Backend/oauth-broker` dizininde `npm start`).

Düzeltmenin doğrulaması: 3 Swift test tanımı (4 senaryo) ve 3 broker testi başarılı; SwiftFormat 114 dosyada temiz, SwiftLint strict 0 ihlal, iOS derlemesi başarılı. Xcode, kurulu CoreSimulator servisinin SDK'ya göre eski olduğunu bildirdi; bu turda simülatörde etkileşimli çalışma testi yapılmadı.


## MVP akışı — 31 Ekim 2026

Güncel kapsam ve kabul koşulları `MVP.md` dosyasında tanımlıdır. Önceki otomatik Health izni adımı değiştirilmiştir: onboarding sonrası isteğe bağlı kaynak seçimi gösterilir; kütüphane yüklenirken yalnızca izin durumu okunur. Strava bağlama eylemleri ortak `StravaConnectionSheet` ekranını kullanır. Ayarlardan dönünce kütüphane yenilenir; boş kütüphanede kaynak yönetimine erişim vardır. AR kamera izni reddedilirse Ayarlar'a yönlendirme sunulur. Aktivite detayındaki kaynak etiketi artık Apple Fitness/Strava kaynağına göre değişir.

`--preview-sources` kaynak seçim ekranını örnek veriyle gösterir. Normal uygulamada onboarding ve kaynak seçiminin tamamlanması ayrı saklanır.


## 3D arazi sunumu — 31 Ekim 2026

- Önizleme 340 pt yüksekliğe çıktı; uydu dokusunu koruyan sıcak ana ışık ve yumuşak ortam ışığı eklendi. AR, gerçek ortam ışığını kullanmaya devam eder.
- Arazi kesitleri dipten yukarı yumuşayan toprak/adaçayı tonlarında; modelin altında ince, yuvarlatılmış bir taban var. Yeni geometri, AR'nin gerçek bounds ölçümüne dahildir.
- Rota açık renk kontur üzerinde daha belirgin çizilir. Kontur ve renkli çizgi birbirini kapatmaması için küçük bir dikey ayrım kullanır; her ikisi gerçek araziyi takip eder. Başlangıç/bitiş küçük yeşil ve kil rengi 3D işaretlerle gösterilir.
- “Top view” kuzey yukarı kuşbakışı kadraja, “Orbit view” başlangıç açısına döner. Sıfırlama orbit kadrajını geri getirir; Reduce Motion açı geçişini anlık yapar.
- Başlangıç/bitiş açıklamaları ve görünür Apple/Mapzen atfı sahnenin altında; kaynak menüsü iki veri sağlayıcısına ulaşır. Etiketler kamera kontrolünü erişilebilirlikte gizlemez.
- Yükleme ve hata durumları dekoratif topoğrafik çizgiler, kısa metinler ve tekrar deneme ile mevcut tasarım diline uyar.

Doğrulama: iPhone ve Simulator derlemeleri başarılı; harita etkileşimi ve canlı verili 3D kamera/kaynak menüsü testleri 2/2 geçti (`/tmp/runscapear-polish-ui-v2.xcresult`). Son renk/ışık düzeninden sonra 3D kontroller yeniden geçti; son rota katman ayrımı simülatörde görsel olarak doğrulandı. SwiftLint strict 136 dosyada temiz, format ve diff kontrolü başarılı. Görseller `Screenshots/OutdoorUI/terrain-polished-orbit.png` ve `terrain-polished-top.png` altında. Canlı UI testi varsayılan olarak atlanır; yerelde `TEST_RUNNER_RUN_LIVE_TERRAIN_TEST=1 xcodebuild ... -only-testing:RunScapeARUITests/MVPFlowTests/testTerrainCameraControlsWithLiveData test` ile etkinleştirilir.

Fiziksel iPhone yükleme denemesi cihaz kilitli olduğundan reddedildi; kilit açıldıktan sonra son sürüm tekrar yüklenmelidir.

Son rota katman ayrımıyla da canlı 3D kontrol testi geçti (`/tmp/runscapear-polish-verified.xcresult`); iki sunum görseli bu son sonuçtan güncellendi.

Kullanıcı cihaz kilidini açtıktan sonra son görsel iyileştirmeleri içeren sürüm iPhone'a başarıyla yüklendi. Önceki kilit nedeniyle yükleme engeli giderildi.
