class MachineConditionsController < ApplicationController
  before_action :authenticate_user!
  rate_limit to: 50, within: 5.minutes, only: :update, name: "machine_conditions_update"

  def destroy
    user = current_user.nil? ? nil : current_user
    mcx = MachineCondition.find(params[:id])
    us = UserSubmission.find_by(machine_condition_id: mcx.id)

    if user && (user.id == mcx.user_id)
      us&.update(deleted_at: Time.now)
      mcx.destroy
    end

    head :ok
  end

  def update
    mcx = MachineCondition.find(params[:id])
    return head :ok unless current_user.id == mcx.user_id
    return head :unprocessable_content if MachineCondition.comment_too_long?(params[:comment])

    us = UserSubmission.find_by(machine_condition_id: mcx.id)

    if us
      us.comment = params[:comment]
      us.submission = "#{us.user_name} commented on #{us.machine_name} at #{us.location_name} in #{us.city_name}. They said: #{params[:comment]}" if us.user_name.present? && us.machine_name.present? && us.location_name.present? && us.city_name.present?
      us.save
    end

    mcx.update(condition_params)

    head :ok
  end

  private

  def condition_params
    params.permit(:comment)
  end
end
