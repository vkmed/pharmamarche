# PharmaMarché

كل أدوية الموردين في مكان واحد. الموردون (أو المدير) يرفعون قوائم الأسعار (PDF)،
والصيدلية تعمل طلبية واحدة، فتُقسَّم على الموردين وتُرسل لكل مورد جزؤه عبر واتساب.

- `app/` — التطبيق (Flutter: iPhone، Android، الويب).
- `supabase/migrations/` — قاعدة البيانات (Supabase، مع RLS).
- `.github/workflows/` — البناء: TestFlight للآيفون، وAPK للأندرويد.

## اختيار المورد لكل دواء
1. المورد الذي حددته الصيدلية لهذا الدواء بالذات.
2. ثم الموردون المفضلون بترتيبهم: الأول الذي عنده الدواء.
3. وإلا: الأرخص.
ويمكن تغيير المورد لأي سطر في الطلبية يدويًا.

## التشغيل محليًا
```
cd app
flutter run --dart-define=SUPABASE_URL=https://<ref>.supabase.co --dart-define=SUPABASE_ANON_KEY=<publishable key>
```
