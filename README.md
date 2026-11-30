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
