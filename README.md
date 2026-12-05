# GameVault

Steam benzeri bir dijital oyun mağazasının veritabanı katmanı. Tamamı PostgreSQL üzerinde SQL ve PL/pgSQL ile yazıldı, arayüz yok, her şey `psql` ile kullanılıyor.

Projenin asıl problemi **eşzamanlı işlemlerde paranın tutarlı kalması**:

- bir pazar ilanı en fazla bir kez satılır,
- bir kullanıcı aynı bakiyeyi iki kez harcayamaz,
- her cüzdanın bakiyesi her zaman kendi işlemlerinin toplamına eşittir ve negatif olamaz.

Bütün kurallar veritabanının içinde (constraint, trigger, fonksiyon, transaction) olduğu için sorguyu kim gönderirse göndersin geçerli.

Veritabanı Sistemleri dersi dönem projesi, İdil Türe, Arel Üniversitesi.

## Kurulum

PostgreSQL 16 veya üstü gerekiyor.

```bash
createdb -U postgres gamevault
psql -U postgres -d gamevault -f run_all.sql
```

Kurulum yaklaşık 3 dakika sürüyor. Sonunda iki defter kontrolü de `0` yazmalı. Sadece şema ve katalog için (birkaç saniye):

```bash
psql -U postgres -d gamevault -v noseed=1 -f run_all.sql
```

## Menü

```bash
psql -U postgres -d gamevault -f menu/menu.sql
```

Menü sadece psql komutlarıyla (`\prompt`, `\echo`, `\if`, `\gset`, `\ir`) yazıldı. Açılışta giriş ve kayıt ekranı var. Şifreler `pgcrypto` ile bcrypt hash'i olarak saklanıyor, menüde yazılırken ekranda görünmüyor. Giriş fonksiyonları (`login_user`, `login_publisher`, `login_admin`) yanlış kullanıcı adında da yanlış şifrede de aynı hatayı veriyor; banlı kullanıcı giriş yapamıyor. Bir kural ihlal edilirse hata kodu (örneğin `GV002: insufficient funds`) gösteriliyor ve menü devam ediyor.

Demo hesaplar:

| Rol | Giriş | Şifre |
|---|---|---|
| Oyuncu | `idil` | `idil123` |
| Oyuncu | diğer kullanıcılar (ör. `berrygamer1`) | `gamevault` |
| Yayıncı | şirket adı (ör. `ConcernedApe`, `Gameloft`) | `publisher123` |
| Admin | `idil@gamevault.test` | `admin123` |

## Dataset

Dataset'i kendimiz oluşturduk, iki parçadan oluşuyor.

**1. Katalog (`data/catalog/`, elle hazırlandı).** CSV dosyaları `\copy` ile okunuyor ve tablolara doğrudan değil API fonksiyonlarıyla ekleniyor, böylece bütün kurallar veriye de uygulanıyor.

| Dosya | Satır | İçerik |
|---|---|---|
| `games.csv` | 55 | Oyunlar (Stardew Valley, Disney Dreamlight Valley, Coral Island, Hades…), yayıncı, geliştirici, etiket, platform |
| `dlcs.csv` | 17 | Ek paketler ve ana oyunları |
| `bundles.csv` | 9 | Paketler ve içerikleri |
| `companies.csv` | 60 | Şirketler (geliştirici, yayıncı ya da ikisi birden) |
| `tags.csv` | 29 | Etiketler |
| `achievements.csv` | 41 | Başarımlar (listede olmayan oyunlara 5 genel başarım eklenir) |
| `items.csv` | 34 | Oyun içi eşyalar |
| `admins.csv` | 3 | Yöneticiler |

Fiyatlar GameVault'un kendi TL fiyatlarıdır.

**2. Kullanıcı ve hareket verisi (`sql/51_generate.sql`, SQL ile üretildi).** `setseed` ile her kurulumda aynı veri çıkar. Üretim sadece function'larla yapılıyor; 50 000 sipariş denemesi `\gexec` ile 2 000'lik parçalara bölünüp her parça ayrı transaction'da çalışıyor. Yaş sınırı, yetersiz bakiye gibi kurallara takılan denemeler atlanıyor.

| Tablo | Satır (yaklaşık) |
|---|---|
| app_user | 5 000 (%8'i 18 yaş altı, 50'si banlı) |
| orders / order_line | 45 000 / 59 000 |
| license | 62 000 |
| wallet_tx | 113 000 |
| play_session / unlock / review | 60 000 / 26 000 / 7 000 |
| item / listing | 5 000 / 3 000 |
| refund_req | 300 |

İlk kullanıcı `idil`. Stardew Valley ve Disney Dreamlight Valley'e sahip, oynama geçmişi ve incelemeleri var; demo için kullanılabilir.

Üretilen verinin tamamını CSV olarak dışa aktarmak için:

```bash
psql -U postgres -d gamevault -f export_dataset.sql
```

Dosyalar `data/export/` klasörüne yazılır (yaklaşık 18 MB, her kurulumda yeniden üretilebildiği için git'e eklenmiyor).
