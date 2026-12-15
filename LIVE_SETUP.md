# Live karne ke steps (phone se, 5 minute)

Smart School ko live (sab phone me ek saath data) karne ke liye backend chalu karna hai.
Backend tumhara purana Supabase project hai — wahi jo Chai Pe Charcha me use hua tha.
Abhi wo **paused** hai, isiliye app live connect nahi hoga.

## Step 1 — Project resume karo
1. Phone browser me kholo: https://supabase.com/dashboard
2. Apna wala login karo (wahi email jo Chai Pe Charcha ke time use kiya tha)
3. Project `stjesouoidoonxtlldym` par tap karo
4. Agar **"Project paused"** / **"Resume project"** dikhe to dabao
5. 1-2 minute wait karo, status **green / Active** hone do

## Step 2 — Live tables banao (ek SQL run)
1. Left side menu me **SQL Editor** kholo
2. **New query** dabao
3. Is repo ki file `supabase/smart_school_schema.sql` kholo, **pura content copy** karo
4. SQL Editor me paste karke **Run** dabao
5. Neeche **"Success"** aana chahiye

## Step 3 — Ho gaya!
App (v1.2.0 se) pehle se live-wired hai. Jaise hi Step 1 (Resume) aur Step 2 (SQL Run)
dono ho jayenge, **yahi APK live ho jayega** — dobara download/build ki zarurat nahi.
Fir bhi dikkat aaye to mujhe bata dena, main check kar dunga.
Live hone ke baad:
- Principal app se School Registration hoga (school naam, class range, sections, medium)
- Registration sab apps me live dikhegi
- Teacher ek se zyada classes padha sakega, Hindi/English medium chun sakega
- Attendance, homework, notice sab phones me live sync hoga

> Dhyan: publishable key public hoti hai, app me rahegi. Secret key (`sb_secret_...`) kabhi share mat karna.
