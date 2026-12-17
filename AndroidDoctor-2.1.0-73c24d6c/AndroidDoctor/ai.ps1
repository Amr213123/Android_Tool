# =====================================================================
#  ai.ps1 — فحص AI: بيبعت ملف الأدلة لموديل ويرجّع حكم بالعربي
#  المفتاح بيتحفظ في data\ai-config.json ومش بيطلع في أي رد أو سجل أو تقرير.
# =====================================================================

$script:AiConfigPath = Join-Path $script:DataDir 'ai-config.json'
$script:AiResultsPath = Join-Path $script:DataDir 'ai-results.json'

$script:AiDefaults = [ordered]@{
    provider = 'gemini'
    baseUrl  = 'https://generativelanguage.googleapis.com'
    model    = 'gemini-3.8-flash'
    apiKey   = ''
}
$script:AiConfig = [ordered]@{}
foreach ($k in $script:AiDefaults.Keys) { $script:AiConfig[$k] = $script:AiDefaults[$k] }
$script:AiResults = @{}
$script:AiLastError = ''

function Load-AiConfig {
    if (-not (Test-Path -LiteralPath $script:AiConfigPath)) { return }
    try {
        $raw = Get-Content -LiteralPath $script:AiConfigPath -Raw -Encoding UTF8
        if (-not $raw -or -not $raw.Trim()) { return }
        $o = $raw | ConvertFrom-Json
        foreach ($k in @('provider', 'baseUrl', 'model', 'apiKey')) {
            if ($o.PSObject.Properties[$k]) {
                $v = [string]$o.$k
                if ($v) { $script:AiConfig[$k] = $v }
            }
        }
    } catch {
        Write-Host '  [warn] ai-config.json could not be read.'
    }
}

function Save-AiConfig {
    try {
        $json = $script:AiConfig | ConvertTo-Json -Depth 5
        [System.IO.File]::WriteAllText($script:AiConfigPath, $json, (New-Object System.Text.UTF8Encoding($false)))
        return $true
    } catch {
        return $false
    }
}

function Load-AiResults {
    if (-not (Test-Path -LiteralPath $script:AiResultsPath)) { return }
    try {
        $raw = Get-Content -LiteralPath $script:AiResultsPath -Raw -Encoding UTF8
        if (-not $raw -or -not $raw.Trim()) { return }
        $o = $raw | ConvertFrom-Json
        foreach ($p in $o.PSObject.Properties) { $script:AiResults[$p.Name] = $p.Value }
    } catch { }
}

function Save-AiResults {
    try {
        $json = $script:AiResults | ConvertTo-Json -Depth 8
        [System.IO.File]::WriteAllText($script:AiResultsPath, $json, (New-Object System.Text.UTF8Encoding($false)))
    } catch { }
}

# الردود اللي بتطلع للواجهة: من غير مفتاح أبدًا
function Get-AiPublic {
    $key = [string]$script:AiConfig['apiKey']
    return [ordered]@{
        provider = [string]$script:AiConfig['provider']
        baseUrl  = [string]$script:AiConfig['baseUrl']
        model    = [string]$script:AiConfig['model']
        hasKey   = [bool]($key -and $key.Length -ge 8)
        results  = $script:AiResults
        lastError = $script:AiLastError
    }
}

function Protect-Text {
    param([string]$Text, [int]$Max = 800)
    if (-not $Text) { return '' }
    $key = [string]$script:AiConfig['apiKey']
    $t = $Text
    if ($key -and $key.Length -ge 6) { $t = $t.Replace($key, '***') }
    if ($t.Length -gt $Max) { $t = $t.Substring(0, $Max) + '…' }
    return $t
}

# ------------------------------------------------------------------ HTTP

function Invoke-HttpJson {
    param(
        [string]$Url,
        [string]$Method = 'POST',
        $Headers = @{},
        [string]$Body = '',
        [int]$TimeoutSec = 90
    )
    $res = [ordered]@{ ok = $false; status = 0; text = ''; json = $null; error = '' }
    $req = $null
    try {
        $req = [System.Net.HttpWebRequest]::Create($Url)
        $req.Method = $Method
        $req.Timeout = $TimeoutSec * 1000
        $req.ReadWriteTimeout = $TimeoutSec * 1000
        $req.UserAgent = 'AndroidDoctor/1.1'
        $req.Accept = 'application/json'
        foreach ($k in $Headers.Keys) {
            if ($k -eq 'Content-Type') { $req.ContentType = [string]$Headers[$k] }
            else { $req.Headers[$k] = [string]$Headers[$k] }
        }
        if ($Body) {
            $bytes = [System.Text.Encoding]::UTF8.GetBytes($Body)
            $req.ContentType = 'application/json; charset=utf-8'
            $req.ContentLength = $bytes.Length
            $s = $req.GetRequestStream()
            $s.Write($bytes, 0, $bytes.Length)
            $s.Close()
        }
        $resp = $req.GetResponse()
        $res.status = [int]$resp.StatusCode
        $sr = New-Object System.IO.StreamReader($resp.GetResponseStream(), [System.Text.Encoding]::UTF8)
        $res.text = $sr.ReadToEnd()
        $sr.Close()
        $resp.Close()
        $res.ok = $true
    } catch [System.Net.WebException] {
        $we = $_.Exception
        if ($we.Response) {
            try {
                $res.status = [int]$we.Response.StatusCode
                $sr = New-Object System.IO.StreamReader($we.Response.GetResponseStream(), [System.Text.Encoding]::UTF8)
                $res.text = $sr.ReadToEnd()
                $sr.Close()
                $we.Response.Close()
            } catch { }
            $res.error = $res.text
        } else {
            $res.error = $we.Message
        }
    } catch {
        $res.error = $_.Exception.Message
    } finally {
        if ($req) { try { $req.Abort() } catch { } }
    }
    if ($res.text) {
        try { $res.json = $res.text | ConvertFrom-Json } catch { }
    }
    return $res
}

# ------------------------------------------------------------------ روابط المزوّدين

function Get-GeminiBase {
    $b = ([string]$script:AiConfig['baseUrl']).Trim()
    if (-not $b) { $b = 'https://generativelanguage.googleapis.com' }
    $b = $b.TrimEnd('/')
    if ($b -match '/v1beta$') { return $b }
    if ($b -match '/v1$') { return ($b -replace '/v1$', '/v1beta') }
    return ($b + '/v1beta')
}

function Get-GeminiModelUrl {
    $m = ([string]$script:AiConfig['model']).Trim()
    if ($m -match '^models/') { $m = $m.Substring(7) }
    return ((Get-GeminiBase) + '/models/' + $m + ':generateContent')
}

function Get-OpenAiBase {
    $b = ([string]$script:AiConfig['baseUrl']).Trim()
    if (-not $b) { $b = 'https://api.openai.com/v1' }
    $b = $b.TrimEnd('/')
    if ($b -match '/chat/completions$') { $b = $b.Substring(0, $b.Length - 17) }
    if ($b -notmatch '/v\d+$') { $b = $b + '/v1' }
    return $b
}

function ConvertTo-AiError {
    param([int]$Status, [string]$Body)
    $msg = ''
    $b = [string]$Body
    if ($b -match 'FREE_TIER_VERIFICATION_REQUIRED') {
        $msg = 'المفتاح محتاج توثيق الحساب الأول. افتح aistudio.google.com/apikey، وامسح كود الـQR اللي بيطلبه للتحقق، وبعدها جرّب تاني.'
    } elseif ($Status -eq 429) {
        $msg = 'وصلت لحد الاستخدام المجاني دلوقتي. استنى دقيقة أو دقيقتين وجرّب تاني، أو غيّر الموديل لموديل أخف.'
    } elseif ($Status -eq 401 -or $Status -eq 403) {
        $msg = 'المفتاح مرفوض. اتأكد إنك ناسخه كامل، وإنه لسه شغال من لوحة المزوّد.'
    } elseif ($Status -eq 404) {
        $msg = 'اسم الموديل مش موجود عند المزوّد ده. اضغط «جرّب الاتصال» لعرض الأسماء المتاحة، واكتب واحد منها.'
    } elseif ($Status -eq 400) {
        $msg = 'المزوّد رفض الطلب. تفاصيل الخطأ تحت.'
    } elseif ($Status -eq 0) {
        $msg = 'مش قادر أوصل للمزوّد. اتأكد من اتصال الإنترنت، ومن إن العنوان (base URL) صح.'
    } else {
        $msg = ('المزوّد رجّع خطأ رقم ' + $Status + '.')
    }
    return $msg
}

# ------------------------------------------------------------------ اختبار الاتصال

function Test-AiConnection {
    $provider = [string]$script:AiConfig['provider']
    $key = [string]$script:AiConfig['apiKey']
    if (-not $key) {
        return [ordered]@{ ok = $false; message = 'مفيش مفتاح محفوظ. الصق المفتاح واضغط حفظ.'; models = @(); providerText = '' }
    }
    $models = @()
    if ($provider -eq 'gemini') {
        $url = (Get-GeminiBase) + '/models'
        $r = Invoke-HttpJson -Url $url -Method 'GET' -Headers @{ 'x-goog-api-key' = $key } -TimeoutSec 45
        if ($r.ok -and $r.json -and $r.json.models) {
            foreach ($m in $r.json.models) {
                $nm = [string]$m.name
                if ($nm -match '^models/') { $nm = $nm.Substring(7) }
                $methods = @()
                if ($m.supportedGenerationMethods) { $methods = @($m.supportedGenerationMethods) }
                if ($methods -contains 'generateContent') { $models += $nm }
            }
            $cur = [string]$script:AiConfig['model']
            $exists = ($models -contains $cur)
            $msg = 'المفتاح شغال.'
            if (-not $exists) { $msg = 'المفتاح شغال، بس الموديل «' + $cur + '» مش في القائمة. اختار واحد من الأسماء اللي تحت.' }
            return [ordered]@{ ok = $true; message = $msg; models = @($models); modelFound = $exists; providerText = '' }
        }
        return [ordered]@{
            ok = $false
            message = (ConvertTo-AiError -Status $r.status -Body $r.text)
            models = @()
            providerText = (Protect-Text $r.text 600)
        }
    }

    $url = (Get-OpenAiBase) + '/models'
    $r = Invoke-HttpJson -Url $url -Method 'GET' -Headers @{ 'Authorization' = ('Bearer ' + $key) } -TimeoutSec 45
    if ($r.ok -and $r.json -and $r.json.data) {
        foreach ($m in $r.json.data) { if ($m.id) { $models += [string]$m.id } }
        $models = @($models | Select-Object -First 60)
        $cur = [string]$script:AiConfig['model']
        $exists = ($models -contains $cur)
        $msg = 'المفتاح شغال.'
        if (-not $exists) { $msg = 'المفتاح شغال، بس الموديل «' + $cur + '» مش في القائمة. اختار واحد من الأسماء اللي تحت.' }
        return [ordered]@{ ok = $true; message = $msg; models = @($models); modelFound = $exists; providerText = '' }
    }
    # بعض السيرفرات المحلية مش بتدعم /models — بنجرب طلب صغير
    $probe = Invoke-ModelCall -System 'Reply with the single word OK.' -User 'OK?' -TimeoutSec 45
    if ($probe.ok) {
        return [ordered]@{ ok = $true; message = 'الاتصال شغال (السيرفر مش بيعرض قائمة موديلات).'; models = @(); modelFound = $true; providerText = '' }
    }
    return [ordered]@{
        ok = $false
        message = (ConvertTo-AiError -Status $r.status -Body $r.text)
        models = @()
        providerText = (Protect-Text $r.text 600)
    }
}

# ------------------------------------------------------------------ نداء الموديل

function Invoke-ModelCall {
    param([string]$System, [string]$User, [int]$TimeoutSec = 90)
    $provider = [string]$script:AiConfig['provider']
    $key = [string]$script:AiConfig['apiKey']
    $model = [string]$script:AiConfig['model']
    $out = [ordered]@{ ok = $false; text = ''; status = 0; message = ''; providerText = ''; model = $model; provider = $provider }
    if (-not $key) { $out.message = 'مفيش مفتاح محفوظ.'; return $out }

    if ($provider -eq 'gemini') {
        $body = [ordered]@{
            systemInstruction = [ordered]@{ parts = @([ordered]@{ text = $System }) }
            contents          = @([ordered]@{ role = 'user'; parts = @([ordered]@{ text = $User }) })
            generationConfig  = [ordered]@{ responseMimeType = 'application/json'; maxOutputTokens = 4096 }
        }
        $json = $body | ConvertTo-Json -Depth 12 -Compress
        $r = Invoke-HttpJson -Url (Get-GeminiModelUrl) -Method 'POST' -Headers @{ 'x-goog-api-key' = $key } -Body $json -TimeoutSec $TimeoutSec
        if ($r.ok -and $r.json) {
            $txt = ''
            if ($r.json.candidates) {
                foreach ($c in $r.json.candidates) {
                    if ($c.content -and $c.content.parts) {
                        foreach ($p in $c.content.parts) { if ($p.text) { $txt += [string]$p.text } }
                    }
                }
            }
            if ($txt) { $out.ok = $true; $out.text = $txt; return $out }
            $out.status = $r.status
            $out.message = 'الموديل رجع رد فاضي.'
            if ($r.json.promptFeedback -and $r.json.promptFeedback.blockReason) {
                $out.message = 'الموديل رفض الطلب (blockReason: ' + $r.json.promptFeedback.blockReason + ').'
            }
            $out.providerText = Protect-Text $r.text 600
            return $out
        }
        $out.status = $r.status
        $out.message = ConvertTo-AiError -Status $r.status -Body $r.text
        $out.providerText = Protect-Text $r.text 600
        return $out
    }

    # OpenAI-compatible
    $base = Get-OpenAiBase
    $body = [ordered]@{
        model    = $model
        messages = @(
            [ordered]@{ role = 'system'; content = $System },
            [ordered]@{ role = 'user'; content = $User }
        )
        response_format = [ordered]@{ type = 'json_object' }
    }
    $json = $body | ConvertTo-Json -Depth 12 -Compress
    $r = Invoke-HttpJson -Url ($base + '/chat/completions') -Method 'POST' -Headers @{ 'Authorization' = ('Bearer ' + $key) } -Body $json -TimeoutSec $TimeoutSec
    if (-not $r.ok -and $r.status -eq 400 -and $r.text -match 'response_format|json_object|json mode') {
        # سيرفرات محلية كتير بترفض response_format — بنعيد من غيرها
        $body2 = [ordered]@{
            model    = $model
            messages = @(
                [ordered]@{ role = 'system'; content = $System },
                [ordered]@{ role = 'user'; content = $User }
            )
        }
        $json2 = $body2 | ConvertTo-Json -Depth 12 -Compress
        $r = Invoke-HttpJson -Url ($base + '/chat/completions') -Method 'POST' -Headers @{ 'Authorization' = ('Bearer ' + $key) } -Body $json2 -TimeoutSec $TimeoutSec
    }
    if ($r.ok -and $r.json -and $r.json.choices) {
        $txt = ''
        foreach ($c in $r.json.choices) {
            if ($c.message -and $c.message.content) { $txt += [string]$c.message.content }
        }
        if ($txt) { $out.ok = $true; $out.text = $txt; return $out }
        $out.message = 'الموديل رجع رد فاضي.'
        $out.providerText = Protect-Text $r.text 600
        return $out
    }
    $out.status = $r.status
    $out.message = ConvertTo-AiError -Status $r.status -Body $r.text
    $out.providerText = Protect-Text $r.text 600
    return $out
}

# ------------------------------------------------------------------ ملف الأدلة اللي بيتبعت

# بياخد الدوسيه الكامل ويطلّع نسخة مختصرة: أسماء حزم وصلاحيات وأرقام بس.
# مفيش أي رسايل أو جهات اتصال أو ملفات أو أسماء مستخدمين.
function Get-AiDossier {
    param($Dossier)
    $danger = @()
    foreach ($p in @($Dossier.perms.granted)) {
        $short = ([string]$p) -replace '^android\.permission\.', ''
        if ($script:PermLabels.Contains([string]$p)) { $danger += [string]$script:PermLabels[[string]$p] }
        elseif ($short -match '^(READ_SMS|RECEIVE_SMS|SEND_SMS|READ_CONTACTS|READ_CALL_LOG|CAMERA|RECORD_AUDIO|ACCESS_FINE_LOCATION|QUERY_ALL_PACKAGES|WRITE_SETTINGS|REQUEST_INSTALL_PACKAGES|RECEIVE_BOOT_COMPLETED|PACKAGE_USAGE_STATS|SYSTEM_ALERT_WINDOW|BIND_DEVICE_ADMIN|BIND_NOTIFICATION_LISTENER_SERVICE)$') {
            $danger += $short
        }
    }
    $danger = @($danger | Select-Object -Unique)
    return [ordered]@{
        package        = $Dossier.package
        name           = $Dossier.label
        preinstalled   = [bool]$Dossier.isSystem
        knownSystemApp = [bool]$Dossier.isTrusted
        defaultLauncher = ($Dossier.signals | Where-Object { $_.key -eq 'home' }).Count -gt 0
        install        = [ordered]@{
            source          = $Dossier.install.installerLabel
            sideloaded      = [bool]$Dossier.install.sideloaded
            installedDaysAgo = [int]$Dossier.install.daysSince
            installedDaysAfterSystemBuild = [int]$Dossier.install.daysAfterBuild
            apkInSystemImage = [bool]$Dossier.install.inSystemImage
            targetSdk       = [int]$Dossier.install.targetSdk
            debuggable      = [bool]$Dossier.install.debuggable
        }
        permissions    = [ordered]@{
            overlay         = [bool]$Dossier.perms.overlay
            accessibility   = [bool]$Dossier.perms.accessibility
            deviceAdmin     = [bool]$Dossier.perms.deviceAdmin
            notificationListener = [bool]$Dossier.perms.notifListener
            usageAccess     = [bool]$Dossier.perms.usageAccess
            batteryUnrestricted = [bool]$Dossier.perms.dozeWhitelist
            notable         = $danger
        }
        observed       = [ordered]@{
            foregroundHitsDuringScan = [int]$Dossier.activity.foregroundHits
            capturedWhileAdOnScreen  = [int]$Dossier.activity.captures
            wakeLockCount   = [int]$Dossier.usage.wakeLockCount
            wakeLockMinutes = $Dossier.usage.wakeLockMinutes
            estimatedBatteryMah = $Dossier.usage.powerMah
            scheduledAlarms = [int]$Dossier.usage.alarms
            anrCount        = [int]$Dossier.stability.anr
            crashCount      = [int]$Dossier.stability.crash
        }
        ruleScore      = [int]$Dossier.score
        ruleVerdict    = $Dossier.levelLabel
        apkSha256      = $(if ($Dossier.apk -and $Dossier.apk.available) { [string]$Dossier.apk.sha256 } else { '' })
    }
}

function Get-AiSystemPrompt {
    return @'
أنت مساعد فحص أمان لأجهزة أندرويد. بتستقبل ملف أدلة (JSON) متبني من قراءة حالة الجهاز عبر ADB، ومهمتك تحكم على تطبيق واحد: هل هو مرشح يكون ورا إعلانات مزعجة، أو تجميد للشاشة، أو تغيير لانشر الجهاز؟

قواعد لازم تلتزم بها:
1) كون التطبيق متثبت مع النظام (preinstalled=true) مش دليل على إنه إعلانات. فيسبوك وماسنجر على أجهزة سامسونج مثال على كده.
2) غياب الأدلة مش دليل براءة. لو الأدلة مش كفاية قول "مفيش دليل كافي" ومتخمّنش.
3) كل سبب لازم يستند لحقل موجود في ملف الأدلة (اسمه وقيمته). ممنوع تخترع أرقام أو صلاحيات.
4) الأدلة اللي بتيجي من الفحص (ظهر في المقدمة، والتقاط الإعلان) أقوى من أي استنتاج من مصدر التثبيت.
5) صلاحية الرسم فوق التطبيقات + تسهيل استخدام + مشرف جهاز مع بعض في تطبيق متثبت من بره المتجر = إشارة قوية.
6) اكتب بالعربي المصري البسيط، من غير مبالغة، ومن غير كلام عام.

ردّك لازم يكون JSON فقط، بالشكل ده بالظبط:
{
  "verdict": "مشبوه بدرجة عالية" | "مشبوه" | "محتاج مراجعة" | "مفيش دليل كافي" | "مش مشبوه",
  "score": رقم من 0 لـ 100,
  "confidence": "عالي" | "متوسط" | "منخفض",
  "reasons": ["سبب قصير مبني على دليل", "سبب تاني", "سبب تالت"],
  "action": "خطوة واحدة محددة يعملها المستخدم",
  "what_would_change": "إيه الدليل اللي لو ظهر هيغيّر الحكم"
}
'@
}

function Get-AiUserPrompt {
    param($Slim, $Device)
    $dev = [ordered]@{
        model   = [string]$Device.model
        android = [string]$Device.android
        sdk     = [string]$Device.sdk
    }
    $payload = [ordered]@{ device = $dev; app = $Slim }
    $json = $payload | ConvertTo-Json -Depth 8
    return ("ملف الأدلة:`n" + $json + "`n`nقيّم التطبيق ده وارجع JSON بس.")
}

function ConvertFrom-AiVerdict {
    param([string]$Text, $Slim)
    $res = [ordered]@{
        ok = $false; verdict = 'مفيش دليل كافي'; level = 'unclear'; score = 0
        confidence = 'منخفض'; reasons = @(); action = ''; whatWouldChange = ''; raw = ''
    }
    if (-not $Text) { return $res }
    $t = $Text.Trim()
    $t = $t -replace '^```(json)?', ''
    $t = $t -replace '```$', ''
    $t = $t.Trim()
    $obj = $null
    try { $obj = $t | ConvertFrom-Json } catch { $obj = $null }
    if (-not $obj) {
        $m = [regex]::Match($t, '\{[\s\S]*\}')
        if ($m.Success) {
            try { $obj = $m.Value | ConvertFrom-Json } catch { $obj = $null }
        }
    }
    if (-not $obj) {
        $res.raw = $t
        $res.action = 'الموديل رجّع رد مش بصيغة JSON. جرّب تاني أو غيّر الموديل.'
        return $res
    }
    $v = ''
    if ($obj.PSObject.Properties['verdict']) { $v = [string]$obj.verdict }
    $v = $v.Trim()
    $level = 'unclear'
    if ($v -match 'عالي') { $level = 'high' }
    elseif ($v -match 'مشبوه') { $level = 'suspect' }
    elseif ($v -match 'مراجعة') { $level = 'review' }
    elseif ($v -match 'مش مشبوه|غير مشبوه|آمن|سليم') { $level = 'low' }
    if (-not $v) { $v = 'مفيش دليل كافي' }
    $score = 0
    if ($obj.PSObject.Properties['score']) { try { $score = [int]$obj.score } catch { $score = 0 } }
    if ($score -lt 0) { $score = 0 }
    if ($score -gt 100) { $score = 100 }
    $reasons = @()
    if ($obj.PSObject.Properties['reasons'] -and $obj.reasons) { $reasons = @($obj.reasons | ForEach-Object { [string]$_ }) }
    $res.ok = $true
    $res.verdict = $v
    $res.level = $level
    $res.score = $score
    if ($obj.PSObject.Properties['confidence'] -and $obj.confidence) { $res.confidence = [string]$obj.confidence }
    $res.reasons = $reasons
    if ($obj.PSObject.Properties['action'] -and $obj.action) { $res.action = [string]$obj.action }
    if ($obj.PSObject.Properties['what_would_change'] -and $obj.what_would_change) { $res.whatWouldChange = [string]$obj.what_would_change }
    return $res
}

function Invoke-AiAnalyze {
    param([string]$Package, [switch]$Force)
    $key = [string]$script:AiConfig['apiKey']
    if (-not $key) {
        return [ordered]@{ ok = $false; error = 'مفيش مفتاح محفوظ. افتح «فحص AI» والصق المفتاح الأول.'; needsKey = $true }
    }
    if (-not $Package) { return [ordered]@{ ok = $false; error = 'محتاج اسم الحزمة.' } }

    if (-not $Force -and $script:AiResults.ContainsKey($Package)) {
        $old = $script:AiResults[$Package]
        if ($old -and $old.ok) { return [ordered]@{ ok = $true; cached = $true; result = $old } }
    }

    $ctx = Get-DeviceContext
    $dossier = Build-Dossier -Package $Package -Ctx $ctx
    $slim = Get-AiDossier -Dossier $dossier
    $dev = Get-DeviceInfo
    $sys = Get-AiSystemPrompt
    $usr = Get-AiUserPrompt -Slim $slim -Device $dev
    $call = Invoke-ModelCall -System $sys -User $usr -TimeoutSec 120

    if (-not $call.ok) {
        $script:AiLastError = $call.message
        Add-Log ('فحص AI فشل لـ ' + $Package + ': ' + $call.message) 'err'
        return [ordered]@{
            ok = $false; error = $call.message; providerText = $call.providerText
            status = $call.status; package = $Package
        }
    }
    $verdict = ConvertFrom-AiVerdict -Text $call.text -Slim $slim
    $rec = [ordered]@{
        ok         = $true
        package    = $Package
        label      = $dossier.label
        ts         = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
        provider   = [string]$script:AiConfig['provider']
        model      = [string]$script:AiConfig['model']
        verdict    = $verdict.verdict
        level      = $verdict.level
        score      = $verdict.score
        confidence = $verdict.confidence
        reasons    = @($verdict.reasons)
        action     = $verdict.action
        whatWouldChange = $verdict.whatWouldChange
        ruleScore  = [int]$dossier.score
        ruleVerdict = $dossier.levelLabel
        raw        = (Protect-Text $verdict.raw 1500)
    }
    $script:AiResults[$Package] = $rec
    Save-AiResults
    Add-Log ('فحص AI: ' + $dossier.label + ' → ' + $rec.verdict) 'ok'
    return [ordered]@{ ok = $true; result = $rec; sentFields = @('package','name','install','permissions','observed') }
}

function Clear-AiResults {
    $script:AiResults = @{}
    Save-AiResults
}
