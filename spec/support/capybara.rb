# system spec 드라이버 설정
# CI 의 ubuntu-latest 에 Chrome 이 있고 Selenium Manager 가 chromedriver 를
# 알아서 준비하므로 추가 설치 단계가 필요 없다.
# 대기 시간과 화면 크기의 근거는 .claude/rules/common/testing.md
Capybara.default_max_wait_time = 5
# 아이콘만 있는 버튼은 텍스트가 없어 aria-label 로 찾는다 (shared/_action_menu 의 「더보기」)
Capybara.enable_aria_label = true

# Chrome 158 이 Storage.clearDataForOrigin 의 origin: "*" 를 거부한다
# (invalid argument: * is not a valid URL). Capybara 3.40.0 — 현재 최신이고
# 수정판이 없다 — 의 ChromeDriver#reset! 마지막 줄이 조건 없이 그걸 부른다.
#
# **에러를 삼키면 안 된다.** chromedriver 73 이상에서는 그 한 줄이 유일한 정리
# 작업이라(앞의 clear_storage 는 기본 설정에서 건너뛴다), 삼키면 쿠키가 예제
# 사이로 새어 로그인 상태가 다음 예제로 넘어간다.
#
# 실측으로 와일드카드만 거부되고 **구체적 origin 은 통과**하는 것을 확인했다.
# 그래서 거부되면 앱 오리진으로 다시 부른다.
module ClearStorageForAppOrigin
  WILDCARD_REJECTED = "is not a valid URL".freeze

  def reset!
    super
  rescue Selenium::WebDriver::Error::InvalidArgumentError => e
    raise unless e.message.include?(WILDCARD_REJECTED)

    origin = Capybara.current_session&.server&.base_url
    # storage_types_to_clear 는 ChromeDriver 의 private 메서드다 —
    # prepend 한 모듈 안에서는 같은 인스턴스라 부를 수 있다
    execute_cdp("Storage.clearDataForOrigin", origin: origin, storageTypes: storage_types_to_clear) if origin
    execute_cdp("Network.clearBrowserCookies")
  end
end
Capybara::Selenium::Driver::ChromeDriver.prepend(ClearStorageForAppOrigin)

RSpec.configure do |config|
  config.before(:each, type: :system) do
    driven_by :selenium, using: :headless_chrome, screen_size: [ 1400, 900 ]
  end
end
