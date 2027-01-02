# Pairs with shared/_form_spam_checks. Actions using it must skip_forgery_protection,
# because null_session makes verified_request? return true after a failure
module FormSpamCheck
  MIN_FORM_SECONDS = 3

  private

  def form_spam_reason
    return :csrf unless verified_request?
    return :honeypot if params[:pbm_extra].present?

    loaded_at = Rails.application.message_verifier(:form_spam_check).verified(params[:spam_check_token].to_s)
    return :form_token unless loaded_at

    :too_fast if Time.current.to_i - loaded_at < MIN_FORM_SECONDS
  end
end
