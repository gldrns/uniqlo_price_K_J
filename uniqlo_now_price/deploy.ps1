# Cloudflare 배포 스크립트 (uniqlo_now_price 폴더에서 .\deploy.ps1 실행)

flutter build web --release --dart-define=LIVE_DATA=true
if ($LASTEXITCODE -ne 0) { throw 'flutter build 실패' }

# 최신 조회에 실패할 경우에 표시할 마지막 수집 데이터
Copy-Item server/data/products.json build/web/products.json -Force -ErrorAction Stop

# Flutter 웹과 가격 조회 Worker를 함께 배포
npx --yes wrangler deploy
if ($LASTEXITCODE -ne 0) { throw 'wrangler deploy 실패' }
