# نشر صفحة «طبيب الأندرويد 2.1.0» على Cloudflare Pages

## اللي جوه الفولدر

| الملف | وظيفته |
| --- | --- |
| `index.html` | الصفحة نفسها (عربي RTL، وضع داكن، كل الستايل جواها، مفيش ملفات خارجية). |
| `AndroidDoctor-2.1.0-73c24d6c.zip` | ملف التحميل اللي الزرار بيشاور عليه. |
| `_headers` | كاش و`Content-Type: application/zip` لملف الـzip، وهيدرز أمان. |
| `_redirects` | بيحوّل `/DEPLOY.md` للصفحة الرئيسية عشان ملف التعليمات ميبقاش متاح للزوار. |
| `DEPLOY.md` | الملف ده. |

مهم: `index.html` لازم يكون في جذر المشروع، مش جوه فولدر تاني.

---

## الطريقة الأولى: من الداشبورد (سحب وإفلات)

1. ادخل على <https://dash.cloudflare.com> واعمل حساب لو مفيش.
2. من القايمة الجانبية: **Workers & Pages**.
3. **Create application** ← **Get started** (تبويب Pages) ← **Drag and drop your files**.
4. اكتب اسم المشروع، مثلاً `androiddoctor` (اللينك هيبقى `https://androiddoctor.pages.dev`، ولو الاسم محجوز هيضيف حروف عشوائية).
5. اسحب **`androiddoctor-site.zip`** نفسه في منطقة الرفع (أو اسحب فولدر `androiddoctor-site`).
   الـzip معمول بحيث `index.html` في جذره، فمش هيتحط جوه فولدر زيادة.
6. **Deploy site**.

بعد كده، أي تحديث: افتح المشروع ← **Create a new deployment** ← اختار production أو preview ← ارفع النسخة الجديدة.

ملاحظات الداشبورد:
- السحب والإفلات بياخد **حد أقصى 1000 ملف**، و**25 MiB للملف الواحد**.
- لو ظهر مثلث أحمر جنب ملف، يبقى الملف أكبر من الحد ومارتفعش. لازم ترفع المشروع كله تاني بعد ما تصغّره.

---

## الطريقة التانية: wrangler من الترمنال

محتاج Node.js وnpm على الجهاز.

```bash
# 1) تسجيل الدخول (بيفتح المتصفح مرة واحدة)
npx wrangler login

# 2) عمل المشروع أول مرة بس
npx wrangler pages project create androiddoctor --production-branch main

# 3) النشر (من جوه فولدر المشروع)
cd /path/to/androiddoctor-site
npx wrangler pages deploy . --project-name androiddoctor
```

- كل نشر بعد كده: نفس أمر `deploy`.
- نسخة تجريبية قبل ما تنشر على الأساسي:
  ```bash
  npx wrangler pages deploy . --project-name androiddoctor --branch preview
  ```
- تشوف مشاريعك: `npx wrangler pages project list`
- **wrangler بياخد فولدر مش zip** (ملفات الـzip مش مدعومة في رفع wrangler).

---

## الخطة المجانية: الحدود المهمة

- **25 MiB** أقصى حجم للملف الواحد. ده حد ثابت في Cloudflare Pages، مش بس الخطة المجانية.
  أكبر ملف هنا `160 كيلوبايت`، فمفيش أي مشكلة.
- **20,000 ملف** للموقع على الخطة المجانية (100,000 على الخطط المدفوعة).
- **500 عملية build في الشهر** على الخطة المجانية (بتخص مشاريع الـGit integration؛ الرفع المباشر بيتحسب deployments).
- الـdeployments بتتحفظ **30 يوم**، وأحدث 100 deployment دايمًا متاحين مع نسخة الـproduction الحالية.
- الطلبات والـbandwidth غير محدودة على الخطة المجانية.
- صفحة الحدود الرسمية: <https://developers.cloudflare.com/pages/platform/limits/>

لو الملف كبر عن 25 MiB يوم من الأيام، الطريق الرسمي إنك تحطه على **R2** وتخدمه من هناك.

---

## دومين مخصص (اختياري)

المشروع ← **Custom domains** ← **Set up a domain**. لو الدومين على Cloudflare، الـDNS بيتظبط لوحده.

---

## التحقق بعد النشر

1. افتح `https://<project-name>.pages.dev` · الصفحة لازم تطلع عربي من اليمين للشمال، والزرار في النص.
2. اضغط زرار التحميل · لازم ينزّل `AndroidDoctor-2.1.0.zip` (اسم الملف عند التحميل، والأصل `AndroidDoctor-2.1.0-73c24d6c.zip`).
3. جرّب تفتح `https://<project-name>.pages.dev/AndroidDoctor-2.1.0-73c24d6c.zip` · لازم يتحمّل كـ `application/zip` من الـ`_headers`.
4. بصمة الملف بعد التحميل لازم تطلع:
   ```
   8e90955ae17c4131cd3e760abd4e7bdf95c5e3934de63f4ed9e475a52f480f0d
   ```

---

## ملاحظة على الاتجاه الحالي في Cloudflare

Cloudflare بقت بتوجّه المواقع الساكنة الجديدة ناحية **Workers Static Assets** (`wrangler deploy`).
Cloudflare Pages بـ Direct Upload لسه شغال ومظبوط للفولدر ده، ولو حبيت تنقل لـ Workers Static Assets
نفس الملفات بتشتغل زي ما هي (الفولدر كـ assets directory).
