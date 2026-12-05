# Store listings

The text for the Google Play and App Store listings, in English, Simplified Chinese (mainland China), Traditional
Chinese (Hong Kong) and Traditional Chinese (Taiwan). Each field is in its own block, ready to paste.

## Before changing it

- Every claim must match the code, [SECURITY.md](SECURITY.md) and [FEATURES.md](FEATURES.md). Update this file when
  a feature it mentions changes.
- "Post-quantum" describes only Android's file encryption (ML-KEM-768 + X25519). The vault, backups and transfers
  use 256-bit symmetric encryption, which known quantum attacks do not break, so the listings call it
  "quantum-resistant". The iOS app has no post-quantum algorithm, so its listing says "quantum-resistant" only.
  Decoy recovery uses a classic X25519 sealed box ([FORMAT.md](FORMAT.md)), so the claim is made for "your vault and
  backups", not for everything.
- No ranking claims ("best", "#1"), and no "audited", "military-grade", "unhackable", "quantum-proof" or
  "unbypassable".
- The App Store text names no other mobile platform (App Review Guideline 2.3.10), so it leaves out "Android" and
  "BlackBerry". Its keywords name no other app (2.3.7) and skip words already in the name or subtitle.
- The Chinese text uses the app's own terms: 密码库 / 密碼庫, 主密码 / 主密碼, 助记词 / 助記詞, 诱饵 / 誘餌,
  两步验证码 / 兩步驗證碼, 密码库健康 / 密碼庫健康. Hong Kong text uses Hong Kong wording (密鑰, 硬件, 網絡, 屏幕, 相片,
  這部 iPhone) and Taiwan text uses Taiwan wording (金鑰, 硬體, 網路, 螢幕, 位元, 這支 iPhone).

| Field | Limit |
|---|---|
| Play short description | 80 characters |
| Play full description | 4,000 characters |
| App Store subtitle | 30 characters |
| App Store promotional text | 170 characters (can change without a new app version) |
| App Store keywords | 100 characters, comma-separated |
| App Store description | 4,000 characters |

| Section | Google Play language | App Store Connect localization |
|---|---|---|
| English | English (United States) – en-US | English (U.S.) |
| 简体中文 | Chinese (Simplified) – zh-CN | Chinese (Simplified) |
| 繁體中文（香港） | Chinese (Hong Kong) – zh-HK | Chinese (Hong Kong) |
| 繁體中文（台灣） | Chinese (Traditional) – zh-TW | Chinese (Traditional) |

## English

### Google Play

#### Short description

Option A:

```text
Quantum-resistant offline password manager. No internet, no cloud, open source.
```

Option B:

```text
Offline password manager. Post-quantum file encryption, no internet permission.
```

#### Full description

```text
PassVault is an offline password manager built to stay secure even against future quantum computers. Your vault lives on your phone and nowhere else: no account, no cloud, no ads, no analytics.

⚛️ QUANTUM-RESISTANT ENCRYPTION
• Your vault and backups are protected only by 256-bit symmetric encryption (XChaCha20-Poly1305). There is no RSA or elliptic-curve step, the kind of encryption a quantum computer could break, so encrypted copies taken today cannot be opened later by breaking the encryption.
• Post-quantum file encryption: encrypt documents and photos with ML-KEM-768, the post-quantum standard NIST published in 2024, combined with X25519. A file stays secret unless both are broken, so files you keep for years are protected against "harvest now, decrypt later" attacks. Uses the open age format (age 1.3.0 or later on a computer).

🔐 YOUR PHONE ONLY
• No internet permission: PassVault cannot send your data anywhere. There is no server to breach.
• The vault key is locked by your master password (Argon2id) and by a secret held in your phone's secure hardware, so a copy of the app's files cannot be opened on another device. PassVault requires hardware-backed key storage.
• Fingerprint or face unlock releases the key from the secure hardware. It is not just a screen in front of the vault.
• After 10 wrong passwords in a row, the vault is erased.
• Every export asks for your master password again, even after fingerprint unlock.
• Encrypted backups resist password guessing: every guess costs 256 MB of memory (Argon2id).
• Optional decoy vault: a second password that opens a separate vault, for when someone makes you unlock the app.
• Screenshots and screen recording are blocked. Copied passwords are cleared from the clipboard after a delay you choose. The app locks itself when you leave it or turn off the screen.

₿ SEED PHRASES, KEPT APART
• Wallet recovery phrases (12 or 24 BIP-39 words, with an optional passphrase) or private keys, in their own encrypted section.
• New phrases come from two independent random sources, each checked before use. Every word and checksum is verified, so typos are caught before you save.
• Seed phrases are never copied to the clipboard and never exported in CSV. PassVault never connects to a wallet.

🔑 AUTOFILL THAT ASKS FIRST
• Autofill for apps and browsers, off until you turn it on. PassVault shows which app is asking and fills only after you confirm, then locks again.

📁 EVERYTHING ELSE YOU NEED
• Logins with any number of custom fields, payment cards, secure notes, groups, favorites and search.
• Two-factor (TOTP) codes generated offline: scan a QR code or a screenshot, type the setup key, or import an authenticator's "transfer accounts" QR codes.
• Password history (the last 10 per field), expiry reminders, and a generator for 12 to 128 characters.
• Vault health: an on-device report of reused, weak and old passwords. Nothing is looked up online.
• Import from BlackBerry Password Keeper (.pkb2), KeePass (.kdbx), Bitwarden, 1Password and browser CSV exports, entirely on the phone.
• Move to a new phone with no network: scan an animated QR code, protected by a separate one-time code. Works between Android and iOS.
• Automatic encrypted backups to a folder you choose. PassVault never goes online: let your trusted cloud drive, NAS or computer sync app copy that folder off the phone.

🔍 OPEN SOURCE
PassVault is open source (GPL-3.0): anyone can read its code, security model and file formats. It has not yet had an independent security audit. It cannot recover a forgotten master password, so keep an encrypted backup.
```

### App Store

#### Subtitle

```text
Offline Password Manager
```

#### Promotional text

```text
Quantum-resistant encryption, and no internet, account or cloud. Your passwords, 2FA codes and seed phrases stay encrypted on this iPhone.
```

#### Keywords

```text
quantum,encrypted,vault,secure,2fa,authenticator,totp,seed phrase,bip39,crypto wallet,autofill
```

#### Description

```text
PassVault is an offline password manager built to stay secure even against future quantum computers. Your vault lives on your iPhone and nowhere else: no account, no cloud, no ads, no analytics.

⚛️ QUANTUM-RESISTANT ENCRYPTION
• Your vault and backups are protected only by 256-bit symmetric encryption (XChaCha20-Poly1305). There is no RSA or elliptic-curve step, the kind of encryption a quantum computer could break, so encrypted copies taken today cannot be opened later by breaking the encryption.
• Even Grover's algorithm, the best known quantum attack on this kind of encryption, would still need about 2^128 steps to find a 256-bit key: far beyond reach.

🔐 YOUR IPHONE ONLY
• PassVault contains no networking code and never connects to the internet. There is no server to breach.
• The vault key is locked by your master password (Argon2id) and by a secret kept in the Keychain for this device only, so a copy of the app's files, or an iPhone backup restored to another device, cannot be opened.
• Face ID or Touch ID releases the key through the Secure Enclave. It is not just a screen in front of the vault.
• After 10 wrong passwords in a row, the vault is erased.
• Every export asks for your master password again, even after Face ID or Touch ID.
• Encrypted backups resist password guessing: every guess costs 256 MB of memory (Argon2id).
• Optional decoy vault: a second password that opens a separate vault, for when someone makes you unlock the app.
• The app is covered in the app switcher. Copied passwords stay on this device (no Universal Clipboard) and expire after a delay you choose. The app locks itself when you leave it or lock the iPhone.

₿ SEED PHRASES, KEPT APART
• Wallet recovery phrases (12 or 24 BIP-39 words, with an optional passphrase) or private keys, in their own encrypted section.
• New phrases come from two independent random sources, each checked before use. Every word and checksum is verified, so typos are caught before you save.
• Seed phrases are never copied to the clipboard and never exported in CSV. PassVault never connects to a wallet.

🔑 AUTOFILL THAT ASKS FIRST
• Password AutoFill in Safari and apps. PassVault unlocks with your password, Face ID or Touch ID, shows the logins for that site first, fills the one you pick, then locks again.
• Nothing is shared with iOS unless you turn on "Show logins above the keyboard", which shares websites and usernames, never passwords.

📁 EVERYTHING ELSE YOU NEED
• Logins with any number of custom fields, payment cards, secure notes, groups, favorites and search.
• Two-factor (TOTP) codes generated offline: scan a QR code or a screenshot, type the setup key, or import an authenticator's "transfer accounts" QR codes.
• Password history (the last 10 per field), expiry reminders, and a generator for 12 to 128 characters.
• Vault health: an on-device report of reused, weak and old passwords. Nothing is looked up online.
• Import Password Keeper (.pkb2), KeePass (.kdbx), Bitwarden, 1Password and browser CSV exports, entirely on the device.
• Move to a new phone with no network: scan an animated QR code, protected by a separate one-time code. Works with PassVault on any phone.
• Automatic encrypted backups to a folder you choose in Files. PassVault never goes online: let iCloud Drive, your NAS or another trusted sync app copy that folder off the device.

🔍 OPEN SOURCE
PassVault is open source (GPL-3.0): anyone can read its code, security model and file formats. It has not yet had an independent security audit. It cannot recover a forgotten master password, so keep an encrypted backup.
```

## 简体中文 (zh-CN)

### Google Play

#### Short description

Option A:

```text
抗量子的离线密码管理器。不联网、不上云、开源。
```

Option B:

```text
离线密码管理器。后量子文件加密，无联网权限。
```

#### Full description

```text
PassVault 是一款离线密码管理器，即使面对未来的量子计算机也能保持安全。你的密码库只存放在你的手机上，别无他处：无需账号，没有云端，没有广告，没有数据分析。

⚛️ 抗量子加密
• 你的密码库和备份仅由 256 位对称加密（XChaCha20-Poly1305）保护，其中没有任何 RSA 或椭圆曲线环节，而这正是量子计算机能够破解的加密类型。因此，今天被复制走的加密副本，将来也无法通过破解加密来打开。
• 后量子文件加密：使用 ML-KEM-768（美国国家标准与技术研究院 NIST 于 2024 年发布的后量子标准）结合 X25519 加密文档和照片。只有两者同时被攻破，文件才会泄露，因此长期保存的文件也能抵御“先窃取、后解密”攻击。采用开放的 age 格式（电脑上需使用 age 1.3.0 或更高版本）。

🔐 只在你的手机上
• 无联网权限：PassVault 无法把你的数据发送到任何地方，也没有可被攻破的服务器。
• 密码库密钥由你的主密码（Argon2id）和保存在手机安全硬件中的设备机密共同锁定，因此即使复制了 App 的文件，也无法在其他设备上打开。PassVault 要求设备具备硬件支持的密钥存储。
• 指纹或面部解锁会从安全硬件中释放密钥，而不只是挡在密码库前的一道界面。
• 连续输错 10 次密码，密码库将被清除。
• 每次导出都需要再次输入主密码，即使已用指纹解锁。
• 加密备份能抵御密码猜测：每猜一次都要消耗 256 MB 内存（Argon2id）。
• 可选的诱饵密码库：另一个密码会打开一个独立的密码库，用于被人强迫解锁 App 的情况。
• 禁止截屏和录屏。复制的密码会在你设定的时间后从剪贴板清除。离开 App 或关闭屏幕后，App 会自动锁定。

₿ 助记词，单独保管
• 钱包助记词（12 或 24 个 BIP-39 单词，可附加 BIP-39 密码短语）或私钥，存放在独立的加密分区中。
• 新生成的助记词来自两个独立的随机源，每个随机源使用前都会经过检测。每个单词和校验和都会被验证，保存前就能发现输入错误。
• 助记词绝不会被复制到剪贴板，也不会导出到 CSV。PassVault 从不连接任何钱包。

🔑 先确认，再填充
• 可为 App 和浏览器自动填充，默认关闭，需要你手动开启。PassVault 会显示是哪个 App 在请求，经你确认后才会填充，随后再次锁定。

📁 其他实用功能
• 登录信息可添加任意数量的自定义字段，另有银行卡、安全笔记、分组、收藏和搜索。
• 离线生成两步验证码（TOTP）：扫描二维码或截图、输入设置密钥，或导入验证器 App 的“转移账号”二维码。
• 密码历史（每个字段保留最近 10 个）、到期提醒，以及 12 至 128 个字符的密码生成器。
• 密码库健康：在设备上检查重复使用、强度弱和长期未更换的密码，不会联网查询。
• 导入 BlackBerry Password Keeper（.pkb2）、KeePass（.kdbx）、Bitwarden、1Password 以及浏览器导出的 CSV，全程在手机上完成。
• 无需网络即可换机：扫描动态二维码，并由单独显示的一次性传输码保护。支持 Android 与 iOS 互传。
• 自动加密备份到你选择的文件夹。PassVault 从不联网：可让你信任的云盘、NAS 或电脑同步应用把该文件夹同步到手机之外。

🔍 开源
PassVault 是开源软件（GPL-3.0）：任何人都可以查阅它的代码、安全模型和文件格式。它尚未经过独立的安全审计。PassVault 无法找回忘记的主密码，请保留一份加密备份。
```

### App Store

#### Subtitle

```text
抗量子加密 · 离线密码管理器
```

#### Promotional text

```text
抗量子加密，不联网、无需账号、没有云端。你的密码、两步验证码和助记词都加密保存在这台 iPhone 上。
```

#### Keywords

```text
量子,密码本,保险箱,两步验证,验证器,TOTP,助记词,钱包,私钥,自动填充,备份
```

#### Description

```text
PassVault 是一款离线密码管理器，即使面对未来的量子计算机也能保持安全。你的密码库只存放在你的 iPhone 上，别无他处：无需账号，没有云端，没有广告，没有数据分析。

⚛️ 抗量子加密
• 你的密码库和备份仅由 256 位对称加密（XChaCha20-Poly1305）保护，其中没有任何 RSA 或椭圆曲线环节，而这正是量子计算机能够破解的加密类型。因此，今天被复制走的加密副本，将来也无法通过破解加密来打开。
• 即使是 Grover 算法（针对此类加密已知最强的量子攻击），要找出一个 256 位密钥仍需约 2^128 步运算，远远超出可行范围。

🔐 只在你的 iPhone 上
• PassVault 不含任何联网代码，从不连接互联网，也没有可被攻破的服务器。
• 密码库密钥由你的主密码（Argon2id）和保存在钥匙串中、仅限本设备使用的设备机密共同锁定，因此无论是 App 文件的副本，还是恢复到另一台设备上的 iPhone 备份，都无法打开密码库。
• 面容 ID 或触控 ID 通过安全隔区释放密钥，而不只是挡在密码库前的一道界面。
• 连续输错 10 次密码，密码库将被清除。
• 每次导出都需要再次输入主密码，即使已用面容 ID 或触控 ID 解锁。
• 加密备份能抵御密码猜测：每猜一次都要消耗 256 MB 内存（Argon2id）。
• 可选的诱饵密码库：另一个密码会打开一个独立的密码库，用于被人强迫解锁 App 的情况。
• App 在 App 切换器中会被遮盖。复制的密码只保留在本设备上（不经过通用剪贴板），并在你设定的时间后失效。离开 App 或锁定 iPhone 后，App 会自动锁定。

₿ 助记词，单独保管
• 钱包助记词（12 或 24 个 BIP-39 单词，可附加 BIP-39 密码短语）或私钥，存放在独立的加密分区中。
• 新生成的助记词来自两个独立的随机源，每个随机源使用前都会经过检测。每个单词和校验和都会被验证，保存前就能发现输入错误。
• 助记词绝不会被复制到剪贴板，也不会导出到 CSV。PassVault 从不连接任何钱包。

🔑 先确认，再填充
• 在 Safari 和 App 中自动填充密码。PassVault 通过主密码、面容 ID 或触控 ID 解锁，优先显示当前网站的登录信息，填充你选择的那一项，然后再次锁定。
• 除非你开启“在键盘上方显示登录信息”，否则不会与 iOS 共享任何内容；开启后也只共享网站和用户名，绝不共享密码。

📁 其他实用功能
• 登录信息可添加任意数量的自定义字段，另有银行卡、安全笔记、分组、收藏和搜索。
• 离线生成两步验证码（TOTP）：扫描二维码或截图、输入设置密钥，或导入验证器 App 的“转移账号”二维码。
• 密码历史（每个字段保留最近 10 个）、到期提醒，以及 12 至 128 个字符的密码生成器。
• 密码库健康：在设备上检查重复使用、强度弱和长期未更换的密码，不会联网查询。
• 导入 Password Keeper（.pkb2）、KeePass（.kdbx）、Bitwarden、1Password 以及浏览器导出的 CSV，全程在设备上完成。
• 无需网络即可换机：扫描动态二维码，并由单独显示的一次性传输码保护。可与任何手机上的 PassVault 互传。
• 自动加密备份到你在“文件”App 中选择的文件夹。PassVault 从不联网：可让 iCloud 云盘、NAS 或其他你信任的同步应用把该文件夹同步到设备之外。

🔍 开源
PassVault 是开源软件（GPL-3.0）：任何人都可以查阅它的代码、安全模型和文件格式。它尚未经过独立的安全审计。PassVault 无法找回忘记的主密码，请保留一份加密备份。
```

## 繁體中文（香港）(zh-HK)

### Google Play

#### Short description

Option A:

```text
抗量子的離線密碼管理器。不連網、不用雲端、開源。
```

Option B:

```text
離線密碼管理器。後量子檔案加密，沒有網絡存取權限。
```

#### Full description

```text
PassVault 是一款離線密碼管理器，即使面對未來的量子電腦亦能保持安全。你的密碼庫只會存放在你的手機上，不會在其他地方：毋須帳戶、沒有雲端、沒有廣告、沒有數據分析。

⚛️ 抗量子加密
• 你的密碼庫及備份只由 256 位元對稱加密（XChaCha20-Poly1305）保護，當中沒有任何 RSA 或橢圓曲線環節，而這正是量子電腦能夠破解的加密類型。因此，今天被複製的加密副本，日後亦無法透過破解加密來打開。
• 後量子檔案加密：以 ML-KEM-768（美國國家標準與技術研究院 NIST 於 2024 年發佈的後量子標準）結合 X25519 加密文件及相片。只有兩者同時被攻破，檔案才會外洩，因此長期保存的檔案亦能抵禦「先竊取、後解密」攻擊。採用開放的 age 格式（電腦需使用 age 1.3.0 或以上版本）。

🔐 只在你的手機上
• 沒有網絡存取權限：PassVault 無法把你的數據傳送到任何地方，亦沒有可被攻破的伺服器。
• 密碼庫密鑰由你的主密碼（Argon2id）及儲存在手機安全硬件中的裝置機密共同鎖定，因此即使複製了 App 的檔案，亦無法在其他裝置上打開。PassVault 需要裝置具備硬件支援的密鑰儲存。
• 指紋或面孔解鎖會從安全硬件中釋出密鑰，而不只是擋在密碼庫前的一個畫面。
• 連續輸入錯誤密碼 10 次，密碼庫便會被清除。
• 每次匯出都要再次輸入主密碼，即使已用指紋解鎖。
• 加密備份能抵禦密碼猜測：每猜一次都要耗用 256 MB 記憶體（Argon2id）。
• 可選用誘餌密碼庫：另一個密碼會打開一個獨立的密碼庫，供被人強迫解鎖 App 時使用。
• 禁止截圖及屏幕錄影。複製的密碼會在你設定的時間後從剪貼簿清除。離開 App 或關閉屏幕後，App 會自動上鎖。

₿ 助記詞，分開保管
• 錢包助記詞（12 或 24 個 BIP-39 單詞，可加上 BIP-39 密語）或私鑰，存放於獨立的加密區域。
• 新產生的助記詞來自兩個獨立的隨機來源，每個來源使用前都會經過檢查。每個單詞及校驗碼都會經過驗證，儲存前已能發現打錯的地方。
• 助記詞絕不會複製到剪貼簿，亦不會匯出成 CSV。PassVault 從不連接任何錢包。

🔑 先確認，後填入
• 可為 App 及瀏覽器自動填入，預設關閉，需由你自行開啟。PassVault 會顯示是哪個 App 提出要求，經你確認後才會填入，然後再次上鎖。

📁 其他實用功能
• 登入資料可加入任意數量的自訂欄位，另有銀行卡、安全筆記、群組、我的最愛及搜尋。
• 離線產生兩步驗證碼（TOTP）：掃描 QR 碼或截圖、輸入設定密鑰，或匯入驗證器 App 的「轉移帳戶」QR 碼。
• 密碼歷史（每個欄位保留最近 10 個）、到期提醒，以及 12 至 128 個字元的密碼產生器。
• 密碼庫健康：在裝置上檢查重複使用、強度不足及長期未更改的密碼，不會上網查詢。
• 匯入 BlackBerry Password Keeper（.pkb2）、KeePass（.kdbx）、Bitwarden、1Password 及瀏覽器匯出的 CSV，全程在手機上完成。
• 毋須網絡即可轉換手機：掃描動態 QR 碼，並由另行顯示的一次性傳輸碼保護。支援 Android 與 iOS 之間互轉。
• 自動加密備份到你選擇的資料夾。PassVault 從不連網：可讓你信任的雲端硬碟、NAS 或電腦同步程式把該資料夾同步到手機以外。

🔍 開源
PassVault 是開源軟件（GPL-3.0）：任何人都可以查閱它的程式碼、安全模型及檔案格式。它尚未經過獨立的安全審計。PassVault 無法找回忘記了的主密碼，請保留一份加密備份。
```

### App Store

#### Subtitle

```text
抗量子加密 · 離線密碼管理器
```

#### Promotional text

```text
抗量子加密，不連網、毋須帳戶、沒有雲端。你的密碼、兩步驗證碼及助記詞都加密保存在這部 iPhone 上。
```

#### Keywords

```text
量子,密碼本,保險箱,兩步驗證,驗證器,TOTP,助記詞,錢包,私鑰,自動填入,備份
```

#### Description

```text
PassVault 是一款離線密碼管理器，即使面對未來的量子電腦亦能保持安全。你的密碼庫只會存放在你的 iPhone 上，不會在其他地方：毋須帳戶、沒有雲端、沒有廣告、沒有數據分析。

⚛️ 抗量子加密
• 你的密碼庫及備份只由 256 位元對稱加密（XChaCha20-Poly1305）保護，當中沒有任何 RSA 或橢圓曲線環節，而這正是量子電腦能夠破解的加密類型。因此，今天被複製的加密副本，日後亦無法透過破解加密來打開。
• 即使是 Grover 算法（目前已知針對這類加密最強的量子攻擊），要找出一個 256 位元密鑰仍需約 2^128 步運算，遠遠超出可行範圍。

🔐 只在你的 iPhone 上
• PassVault 不含任何連網程式碼，從不連接互聯網，亦沒有可被攻破的伺服器。
• 密碼庫密鑰由你的主密碼（Argon2id）及儲存在「鑰匙圈」中、只限此裝置使用的裝置機密共同鎖定，因此無論是 App 檔案的副本，還是還原到另一部裝置的 iPhone 備份，都無法打開密碼庫。
• Face ID 或 Touch ID 透過「安全隔離區」釋出密鑰，而不只是擋在密碼庫前的一個畫面。
• 連續輸入錯誤密碼 10 次，密碼庫便會被清除。
• 每次匯出都要再次輸入主密碼，即使已用 Face ID 或 Touch ID 解鎖。
• 加密備份能抵禦密碼猜測：每猜一次都要耗用 256 MB 記憶體（Argon2id）。
• 可選用誘餌密碼庫：另一個密碼會打開一個獨立的密碼庫，供被人強迫解鎖 App 時使用。
• 在 App 切換器中，App 畫面會被遮蓋。複製的密碼只會留在此裝置上（不使用「通用剪貼板」），並在你設定的時間後失效。離開 App 或鎖定 iPhone 後，App 會自動上鎖。

₿ 助記詞，分開保管
• 錢包助記詞（12 或 24 個 BIP-39 單詞，可加上 BIP-39 密語）或私鑰，存放於獨立的加密區域。
• 新產生的助記詞來自兩個獨立的隨機來源，每個來源使用前都會經過檢查。每個單詞及校驗碼都會經過驗證，儲存前已能發現打錯的地方。
• 助記詞絕不會複製到剪貼簿，亦不會匯出成 CSV。PassVault 從不連接任何錢包。

🔑 先確認，後填入
• 在 Safari 及 App 中自動填入密碼。PassVault 以主密碼、Face ID 或 Touch ID 解鎖，優先顯示該網站的登入資料，填入你選擇的一項，然後再次上鎖。
• 除非你開啟「在鍵盤上方顯示登入資料」，否則不會與 iOS 分享任何內容；開啟後亦只分享網站及用戶名稱，絕不分享密碼。

📁 其他實用功能
• 登入資料可加入任意數量的自訂欄位，另有銀行卡、安全筆記、群組、我的最愛及搜尋。
• 離線產生兩步驗證碼（TOTP）：掃描 QR 碼或截圖、輸入設定密鑰，或匯入驗證器 App 的「轉移帳戶」QR 碼。
• 密碼歷史（每個欄位保留最近 10 個）、到期提醒，以及 12 至 128 個字元的密碼產生器。
• 密碼庫健康：在裝置上檢查重複使用、強度不足及長期未更改的密碼，不會上網查詢。
• 匯入 Password Keeper（.pkb2）、KeePass（.kdbx）、Bitwarden、1Password 及瀏覽器匯出的 CSV，全程在裝置上完成。
• 毋須網絡即可轉換手機：掃描動態 QR 碼，並由另行顯示的一次性傳輸碼保護。可與任何手機上的 PassVault 互轉。
• 自動加密備份到你在「檔案」App 中選擇的資料夾。PassVault 從不連網：可讓 iCloud 雲碟、NAS 或其他你信任的同步程式把該資料夾同步到裝置以外。

🔍 開源
PassVault 是開源軟件（GPL-3.0）：任何人都可以查閱它的程式碼、安全模型及檔案格式。它尚未經過獨立的安全審計。PassVault 無法找回忘記了的主密碼，請保留一份加密備份。
```

## 繁體中文（台灣）(zh-TW)

### Google Play

#### Short description

Option A:

```text
抗量子的離線密碼管理器。不連網、不上雲端、開源。
```

Option B:

```text
離線密碼管理器。後量子檔案加密，沒有網路存取權限。
```

#### Full description

```text
PassVault 是一款離線密碼管理器，即使面對未來的量子電腦也能保持安全。你的密碼庫只存放在你的手機上，不在其他任何地方：不需帳號、沒有雲端、沒有廣告、沒有數據分析。

⚛️ 抗量子加密
• 你的密碼庫和備份僅由 256 位元對稱式加密（XChaCha20-Poly1305）保護，其中沒有任何 RSA 或橢圓曲線的環節，而這正是量子電腦能夠破解的加密類型。因此，今天被複製走的加密副本，將來也無法透過破解加密來開啟。
• 後量子檔案加密：使用 ML-KEM-768（美國國家標準暨技術研究院 NIST 於 2024 年發布的後量子標準）結合 X25519 加密文件和照片。只有兩者同時被攻破，檔案才會外洩，因此長期保存的檔案也能抵禦「先竊取、後解密」攻擊。採用開放的 age 格式（電腦上需使用 age 1.3.0 以上版本）。

🔐 只在你的手機上
• 沒有網路存取權限：PassVault 無法將你的資料傳送到任何地方，也沒有可被攻破的伺服器。
• 密碼庫金鑰由你的主密碼（Argon2id）與存放在手機安全硬體中的裝置機密共同鎖定，因此即使複製了 App 的檔案，也無法在其他裝置上開啟。PassVault 需要裝置具備硬體支援的金鑰儲存區。
• 指紋或臉部解鎖會從安全硬體中釋出金鑰，而不只是擋在密碼庫前的一道畫面。
• 連續輸入錯誤密碼 10 次，密碼庫就會被清除。
• 每次匯出都需要再次輸入主密碼，即使已用指紋解鎖。
• 加密備份能抵禦密碼猜測：每猜一次都要耗用 256 MB 記憶體（Argon2id）。
• 可選用誘餌密碼庫：另一組密碼會開啟一個獨立的密碼庫，用於被人強迫解鎖 App 的時候。
• 禁止螢幕截圖和螢幕錄影。複製的密碼會在你設定的時間後從剪貼簿清除。離開 App 或關閉螢幕後，App 會自動鎖定。

₿ 助記詞，分開保管
• 錢包助記詞（12 或 24 個 BIP-39 單字，可加上 BIP-39 密語）或私鑰，存放在獨立的加密區域。
• 新產生的助記詞來自兩個獨立的亂數來源，每個來源使用前都會經過檢查。每個單字和檢查碼都會經過驗證，儲存前就能發現打錯的地方。
• 助記詞絕不會複製到剪貼簿，也不會匯出成 CSV。PassVault 從不連接任何錢包。

🔑 先確認，再填入
• 可為 App 和瀏覽器自動填入，預設關閉，需要你自行開啟。PassVault 會顯示是哪個 App 提出要求，經你確認後才會填入，接著再次鎖定。

📁 其他實用功能
• 登入資料可加入任意數量的自訂欄位，另有銀行卡、安全筆記、群組、我的最愛和搜尋。
• 離線產生兩步驗證碼（TOTP）：掃描 QR Code 或螢幕截圖、輸入設定金鑰，或匯入驗證器 App 的「轉移帳戶」QR Code。
• 密碼歷史（每個欄位保留最近 10 個）、到期提醒，以及 12 至 128 個字元的密碼產生器。
• 密碼庫健康：在裝置上檢查重複使用、強度不足和長期未更換的密碼，不會上網查詢。
• 匯入 BlackBerry Password Keeper（.pkb2）、KeePass（.kdbx）、Bitwarden、1Password 以及瀏覽器匯出的 CSV，全程在手機上完成。
• 不需網路即可換機：掃描動態 QR Code，並由另外顯示的一次性傳輸碼保護。支援 Android 與 iOS 互轉。
• 自動加密備份到你選擇的資料夾。PassVault 從不連網：可讓你信任的雲端硬碟、NAS 或電腦同步 App 將該資料夾同步到手機以外。

🔍 開源
PassVault 是開源軟體（GPL-3.0）：任何人都能查看它的程式碼、安全模型和檔案格式。它尚未經過獨立的安全稽核。PassVault 無法找回忘記的主密碼，請保留一份加密備份。
```

### App Store

#### Subtitle

```text
抗量子加密 · 離線密碼管理器
```

#### Promotional text

```text
抗量子加密，不連網、免帳號、無雲端。你的密碼、兩步驗證碼和助記詞都加密保存在這支 iPhone 上。
```

#### Keywords

```text
量子,密碼本,保險箱,兩步驗證,驗證器,TOTP,助記詞,錢包,私鑰,自動填入,備份
```

#### Description

```text
PassVault 是一款離線密碼管理器，即使面對未來的量子電腦也能保持安全。你的密碼庫只存放在你的 iPhone 上，不在其他任何地方：不需帳號、沒有雲端、沒有廣告、沒有數據分析。

⚛️ 抗量子加密
• 你的密碼庫和備份僅由 256 位元對稱式加密（XChaCha20-Poly1305）保護，其中沒有任何 RSA 或橢圓曲線的環節，而這正是量子電腦能夠破解的加密類型。因此，今天被複製走的加密副本，將來也無法透過破解加密來開啟。
• 即使是 Grover 演算法（目前已知針對這類加密最強的量子攻擊），要找出一把 256 位元金鑰仍需約 2^128 步運算，遠遠超出可行範圍。

🔐 只在你的 iPhone 上
• PassVault 不含任何連網程式碼，從不連上網際網路，也沒有可被攻破的伺服器。
• 密碼庫金鑰由你的主密碼（Argon2id）與存放在「鑰匙圈」中、僅限此裝置使用的裝置機密共同鎖定，因此無論是 App 檔案的副本，還是回復到另一部裝置的 iPhone 備份，都無法開啟密碼庫。
• Face ID 或 Touch ID 透過「安全隔離區」釋出金鑰，而不只是擋在密碼庫前的一道畫面。
• 連續輸入錯誤密碼 10 次，密碼庫就會被清除。
• 每次匯出都需要再次輸入主密碼，即使已用 Face ID 或 Touch ID 解鎖。
• 加密備份能抵禦密碼猜測：每猜一次都要耗用 256 MB 記憶體（Argon2id）。
• 可選用誘餌密碼庫：另一組密碼會開啟一個獨立的密碼庫，用於被人強迫解鎖 App 的時候。
• 在 App 切換器中，App 畫面會被遮住。複製的密碼只保留在此裝置上（不使用「通用剪貼板」），並在你設定的時間後失效。離開 App 或鎖定 iPhone 後，App 會自動鎖定。

₿ 助記詞，分開保管
• 錢包助記詞（12 或 24 個 BIP-39 單字，可加上 BIP-39 密語）或私鑰，存放在獨立的加密區域。
• 新產生的助記詞來自兩個獨立的亂數來源，每個來源使用前都會經過檢查。每個單字和檢查碼都會經過驗證，儲存前就能發現打錯的地方。
• 助記詞絕不會複製到剪貼簿，也不會匯出成 CSV。PassVault 從不連接任何錢包。

🔑 先確認，再填入
• 在 Safari 和 App 中自動填入密碼。PassVault 以主密碼、Face ID 或 Touch ID 解鎖，優先顯示該網站的登入資料，填入你選擇的那一筆，接著再次鎖定。
• 除非你開啟「在鍵盤上方顯示登入資料」，否則不會與 iOS 分享任何內容；開啟後也只分享網站和使用者名稱，絕不分享密碼。

📁 其他實用功能
• 登入資料可加入任意數量的自訂欄位，另有銀行卡、安全筆記、群組、我的最愛和搜尋。
• 離線產生兩步驗證碼（TOTP）：掃描 QR Code 或螢幕截圖、輸入設定金鑰，或匯入驗證器 App 的「轉移帳戶」QR Code。
• 密碼歷史（每個欄位保留最近 10 個）、到期提醒，以及 12 至 128 個字元的密碼產生器。
• 密碼庫健康：在裝置上檢查重複使用、強度不足和長期未更換的密碼，不會上網查詢。
• 匯入 Password Keeper（.pkb2）、KeePass（.kdbx）、Bitwarden、1Password 以及瀏覽器匯出的 CSV，全程在裝置上完成。
• 不需網路即可換機：掃描動態 QR Code，並由另外顯示的一次性傳輸碼保護。可與任何手機上的 PassVault 互轉。
• 自動加密備份到你在「檔案」App 中選擇的資料夾。PassVault 從不連網：可讓 iCloud 雲碟、NAS 或其他你信任的同步 App 將該資料夾同步到裝置以外。

🔍 開源
PassVault 是開源軟體（GPL-3.0）：任何人都能查看它的程式碼、安全模型和檔案格式。它尚未經過獨立的安全稽核。PassVault 無法找回忘記的主密碼，請保留一份加密備份。
```
