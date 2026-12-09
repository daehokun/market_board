# 자동 갱신 웹 대시보드 설정 (GitHub Pages, 무료)

결과: `https://<내아이디>.github.io/<저장소이름>/` 링크 하나로 휴대폰에서 항상 최신 대시보드 확인.
평일 16:30 KST(한국 마감 후), 월~토 07:00 KST(미국 마감 후)에 자동 갱신됩니다.

## 1. GitHub 가입 & 저장소 만들기
1. https://github.com 가입/로그인
2. 우측 상단 **+ → New repository**
3. Repository name: 예) `market-board` (⚠ **Public** 선택 — 무료 Pages는 공개 저장소만 가능)
4. **Create repository**

## 2. 파일 올리기
1. 저장소 화면의 **uploading an existing file** 클릭
2. 이 폴더(`global-market-dashboard`) 안의 **파일과 `.github` 폴더 전부**를 끌어다 놓기
   (index.html, fetch.ps1, peers.csv, .github 폴더 …)
3. 맨 아래 **Commit changes**

> `.github` 폴더가 업로드 목록에 안 보이면: 저장소에서 **Add file → Create new file** →
> 이름 칸에 `.github/workflows/update.yml` 입력 → `.github\workflows\update.yml` 내용을 붙여넣고 Commit.

## 3. Pages 켜기
1. 저장소 **Settings → Pages**
2. **Build and deployment → Source** 를 **GitHub Actions** 로 선택

## 4. 첫 실행
1. 저장소 **Actions** 탭 → **Update dashboard** → **Run workflow**
2. 2~5분 후 초록 체크가 뜨면 Settings → Pages 에 주소가 표시됩니다 → 휴대폰에 저장(홈 화면 추가 권장)

## 종목 바꾸기
저장소의 `peers.csv` 를 열어 연필(✏) 아이콘으로 편집하거나 새 파일로 덮어쓰기 → Commit.
커밋하면 자동으로 다시 빌드됩니다. (티커 칸이 비어 있어도 이름으로 자동 검색)

## 참고
- 저장소가 공개이므로 `peers.csv`(관심 종목 목록)도 공개됩니다. 민감한 종목은 넣지 마세요.
- 실패 시 이전 데이터가 그대로 유지됩니다 (Actions 탭에서 로그 확인).
- 60일간 저장소 활동이 없으면 GitHub이 예약 실행을 멈출 수 있습니다 → Actions 탭에서 다시 켜기.
