# 인증(로그인·로그아웃) 담당
# 판단 근거는 .claude/rules/notes/auth.md
class SessionsController < ApplicationController
  # 없는 이메일일 때도 bcrypt 를 한 번 돌리기 위한 비교용 다이제스트.
  # 안 돌리면 user 가 nil 일 때 검증을 건너뛰어 응답이 빨라지고, 그 시간차로 계정이 실재하는지 샌다 (실측 205ms 대 0.5ms)

  # BCrypt::Engine.cost 로 박으면 test 에서도 12 로 돌아 스위트가 느려진다
  DUMMY_DIGEST = BCrypt::Password.create(
    "timing-equalizer",
    cost: ActiveModel::SecurePassword.min_cost ? BCrypt::Engine::MIN_COST : BCrypt::Engine.cost
  ).freeze

  skip_before_action :require_login, only: [ :new, :create ]

  # 무차별 대입 대비. IP 가 아니라 이메일 기준인 이유는 현장이 같은 Wi-Fi(NAT) 아래라서다
  rate_limit to: 10, within: 3.minutes, only: :create,
             name: "per-email",
             by: -> { params[:email].to_s.downcase.strip },
             with: -> { too_many_attempts }

  # CPU 고갈 대비. 위의 제한은 이메일마다 버킷이 따로라, 이메일을 바꿔가며 두드리면 한 번도 안 걸린 채 매 요청이 bcrypt 200ms 를 먹는다. 스레드가 3개뿐이라 15 req/s 면 전부 거기 갇혀 앱 전체가 멈춘다 (notes/infra.md)

  # by: 가 상수라 위조할 값이 없다. 막힌 요청은 bcrypt 전에 싸게 거절되므로, 최악의 경우에도 로그인만 막히고 나머지 화면은 산다. 세션이 9시간이라 이미 로그인한 현장 직원은 영향을 받지 않는다
  rate_limit to: 60, within: 3.minutes, only: :create,
             name: "login-global",
             by: -> { "all" },
             with: -> { too_many_attempts }

  def new
    redirect_to root_path if logged_in?
  end

  def create
    # to_s 가 필요하다. params[:email] 은 문자열이라는 보장이 없고, 배열이면 find_by 가 IN (...) 으로 바뀌어 피해자를 찾아내는데 rate limit 의 키는 요청마다 달라져 제한이 통째로 우회된다. 중첩 해시면 TypeError 로 500 이 된다
    user = User.active.find_by(email: params[:email].to_s)

    # user&.authenticate 로 쓰면 nil 일 때 bcrypt 를 건너뛴다 — 그 시간차가 단서가 된다
    authenticated =
      if user
        user.authenticate(params[:password])
      else
        # 결과는 버린다. 시간을 맞추려고 돌릴 뿐이다
        BCrypt::Password.new(DUMMY_DIGEST) == params[:password].to_s
        false
      end

    if authenticated
      # 세션 고정 공격을 막기 위해 로그인 성공 시 세션 ID 를 다시 만든다
      reset_session
      session[:user_id] = user.id
      redirect_to root_path, notice: "로그인했습니다."
    else
      flash.now[:alert] = "이메일 또는 비밀번호가 올바르지 않습니다."
      render :new, status: :unprocessable_entity
    end
  end

  def destroy
    # reset_session 을 redirect 보다 먼저 불러야 한다 — 나중에 부르면 flash 가 세션째로 지워진다
    reset_session
    redirect_to login_path, notice: "로그아웃했습니다."
  end

  private

    # 두 제한이 같은 응답을 낸다. 어느 쪽에 걸렸는지 알려주면
    # 공격자가 이메일별 버킷의 상태를 읽을 수 있다
    def too_many_attempts
      redirect_to login_path,
                  alert: "로그인 시도가 너무 많습니다. 잠시 후 다시 시도해주세요."
    end
end
