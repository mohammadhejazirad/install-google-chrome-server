# Chrome for Testing — GitHub Releases mirror

**English** | [فارسی](#راهنمای-فارسی)

A selective public mirror of the latest **Stable Chrome for Testing** Linux ZIPs for server automation, Puppeteer and Laravel Browsershot. Archives are now distributed through **versioned GitHub Releases** rather than large Git blobs.

## English

### What it does

- Runs each Wednesday at 03:23 UTC, with an optional manually triggered `force_sync` verification.
- Fetches the official Google Chrome for Testing Stable catalog.
- Downloads `linux64` (amd64) and `linux-arm64`, verifies ZIP integrity and SHA-256, then publishes a version-tagged Release.
- Publishes `SHA256SUMS` and `manifest.json` alongside the ZIP archives.
- Updates a small root `manifest.json` only after the release is successfully published and verified.
- Preserves historical Releases; does **not** continuously add large ZIPs to Git history.
- The VPS installer detects system architecture, verifies size and SHA-256, stages replacement and checks the browser before accepting the update.

### Install on Ubuntu/Debian VPS

Download the installer, inspect it, and then run as root:

```bash
curl -fL https://raw.githubusercontent.com/mohammadhejazirad/install-google-chrome-server/main/scripts/install-chrome.sh -o /tmp/install-chrome.sh
less /tmp/install-chrome.sh
sudo bash /tmp/install-chrome.sh
```

Once installed (amd64):

```text
/opt/chrome-for-testing/chrome-linux64/chrome
```

For Laravel / Browsershot / Puppeteer:

```env
PUPPETEER_EXECUTABLE_PATH=/opt/chrome-for-testing/chrome-linux64/chrome
```

For ARM64, the binary path is `/opt/chrome-for-testing/chrome-linux-arm64/chrome`. Note: Chrome's Linux ARM64 availability depends on the upstream Chrome for Testing catalog.

### Force an update / release check

Open **Actions → Mirror Chrome for Testing → Run workflow**. Set `force_sync` to re-fetch and compare already-published release assets; immutable version tags are not replaced. A normal scheduled run skips versions already published.

### Important notes

- The server must reach the GitHub release asset download redirects; some Iranian VPS providers might block these hosts even when `github.com` is reachable.
- GitHub releases are not a substitute for official vendor signatures; hashes compare the downloaded asset with published metadata.
- The old split-file version is preserved in historical Git commits but is no longer updated. Git history itself is **not** rewritten, so existing clones remain compatible.
- Review Chrome for Testing redistribution rights and Google's applicable terms before operating a public mirror.
- This project does not provide all Ubuntu packages needed for Chrome runtime dependencies.

## راهنمای فارسی

این پروژه نسخه **Stable** مرورگر Chrome for Testing را برای سرورهای لینوکسی از منبع رسمی گوگل دریافت می‌کند و به‌جای ذخیره فایل‌های چندصد مگابایتی داخل Git، در **GitHub Releases** منتشر می‌کند.

### نصب روی سرور لینوکسی

```bash
curl -fL https://raw.githubusercontent.com/mohammadhejazirad/install-google-chrome-server/main/scripts/install-chrome.sh -o /tmp/install-chrome.sh
less /tmp/install-chrome.sh
sudo bash /tmp/install-chrome.sh
```

برای Ubuntu / Debian ابتدا اطمینان حاصل کنید مخازن پیش‌فرض سیستم به‌درستی کار می‌کنند؛ نصب‌کننده ممکن است وابستگی‌های موردنیاز Chrome را از آن‌ها دریافت کند.

### مسیر اجرای Chrome

- معماری x86_64: `/opt/chrome-for-testing/chrome-linux64/chrome`
- معماری ARM64: `/opt/chrome-for-testing/chrome-linux-arm64/chrome` (در صورت وجود نسخه رسمی)

نمونه برای Laravel Browsershot:

```env
PUPPETEER_EXECUTABLE_PATH=/opt/chrome-for-testing/chrome-linux64/chrome
```

### به‌روزرسانی خودکار و دستی

GitHub Actions هر چهارشنبه کاتالوگ نسخه Stable را بررسی می‌کند. اگر نسخه جدید وجود داشته باشد ZIPهای رسمی را دانلود و بررسی می‌کند، Release جداگانه می‌سازد و سپس `manifest.json` را به‌روزرسانی می‌کند. برای اجرای دستی، در قسمت **Actions** گزینه **Mirror Chrome for Testing** و سپس **Run workflow** را انتخاب کنید. گزینه `force_sync` برای بررسی دوباره فایل‌های منتشرشده است.

### نکات امنیتی و محدودیت‌ها

- دسترسی به فایل‌های GitHub Releases را حتماً روی VPS ایران تست کنید؛ صرف باز شدن GitHub کافی نیست.
- فایل‌ها با SHA-256 بررسی می‌شوند؛ این روش جایگزین امضای مستقل تأمین‌کننده نیست.
- بسته‌های سیستم‌عامل و کتابخانه‌های موردنیاز Chrome بخشی از این Mirror نیستند.
- این انتقال فقط فایل‌های فعلی را از شاخه اصلی آینده حذف می‌کند و تاریخچه قبلی Git را سبک نمی‌کند.
- قبل از بازنشر عمومی فایل‌های Chrome، شرایط مجوز و بازتوزیع آن‌ها را بررسی کنید.
