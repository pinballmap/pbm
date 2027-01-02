class RegistrationsController < Devise::RegistrationsController
  include FormSpamCheck

  SPAM_MSGS = {
    csrf: "The form expired. Please try again.",
    honeypot: "Our spam check blocked your sign up. Please try again without using autofill.",
    form_token: "The form expired. Please try again.",
    too_fast: "The form was submitted too quickly. Please wait a few seconds and try again."
  }.freeze

  respond_to :json
  skip_forgery_protection only: :create
  rate_limit to: 30, within: 20.minutes, only: :create, name: "registrations_create"

  def create
    @user = User.new(user_params)

    if (reason = form_spam_reason)
      reject_sign_up(reason, SPAM_MSGS[reason])
    elsif is_bot? || params[:security_question] !~ /pinball/i
      reject_sign_up(:security_question, "You failed the security test. Please try again.")
    elsif @user.save
      redirect_to root_path, notice: "Please confirm your account. A link has been emailed to you. If you do not see it, check your SPAM!"
    else
      render action: "new"
    end
  end

  private

  def reject_sign_up(reason, message)
    logger.info("Sign up rejected: #{reason}")
    clean_up_passwords(@user)
    flash.now[:alert] = message
    render :new
  end

  def user_params
    params.require(:user).permit(:email, :password, :password_confirmation, :remember_me, :username)
  end
end
