class UserMachineXrefsController < ApplicationController
  before_action :authenticate_user!

  def show
    umx = UserMachineXref.find_by!(id: params[:id], user_id: current_user.id)
    entry = current_user.profile_life_list_stats(machine_id: umx.machine_id).first

    render partial: "users/life_list_entry", locals: { entry: entry, own_profile: true }
  end

  def create
    Array(params[:machine_id]).each do |machine_id|
      UserMachineXref.find_or_create_by(user: current_user, machine_id: machine_id)
    end
    head :ok
  end

  def destroy
    umx = UserMachineXref.find(params[:id])

    if current_user.id == umx.user_id
      if MachineScoreXref.where(user: current_user, machine_id: umx.machine_id).exists?
        render json: { errors: "Cannot remove a machine that has scores from your list" }, status: :unprocessable_content
        return
      end

      umx.destroy
    end

    head :ok
  end
end
