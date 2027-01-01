class MachineScoreXrefsController < ApplicationController
  SCORE_TOO_LARGE = "Number is too large. Please enter a valid score.".freeze

  has_scope :region
  before_action :authenticate_user!, except: %i[index new]
  rate_limit to: 80, within: 2.minutes, only: :create, name: "msx_create"

  def new
    @all_machines = Machine.select_option_data
    @life_list_machine_ids = current_user ? current_user.user_machine_xrefs.pluck(:machine_id) : []
  end

  def create
    score = params[:score]

    if params[:location_machine_xref_id].present?
      return if score.blank?

      score.gsub!(/[^0-9]/, "")

      return if score.blank? || score.to_i.zero?

      machine_id = LocationMachineXref.where(id: params[:location_machine_xref_id]).pluck(:machine_id).first
      msx = MachineScoreXref.new(location_machine_xref_id: params[:location_machine_xref_id], score: score, user: current_user, machine_id: machine_id)
      msx.save
      msx.create_user_submission
      UserMachineXref.find_or_create_by(user: current_user, machine_id: machine_id)
      head :ok
    else
      if score.blank?
        redirect_to add_score_path, alert: "Score can't be blank."
        return
      end

      score.gsub!(/[^0-9]/, "")

      if score.blank? || score.to_i.zero?
        redirect_to add_score_path, alert: "Score must be a numeric value."
        return
      end

      machine_id = params[:machine_id].to_i
      msx = MachineScoreXref.new(score: score, user: current_user, machine_id: machine_id)
      if msx.save
        msx.create_user_submission
        UserMachineXref.find_or_create_by(user: current_user, machine_id: machine_id)
        redirect_to add_score_path, notice: "Score added!"
      else
        redirect_to add_score_path, alert: "Failed to save score."
      end
    end
  rescue RangeError
    if params[:location_machine_xref_id].present?
      render json: { errors: SCORE_TOO_LARGE }, status: :unprocessable_content
    else
      redirect_to add_score_path, alert: SCORE_TOO_LARGE
    end
  end

  def index
    @msxs = UserSubmission.includes(:machine, :location).where(submission_type: "new_msx", created_at: "2019-05-03T07:00:00.00-07:00"..Date.today.end_of_day, deleted_at: nil).limit(50).order("created_at DESC")
    @msxs = @msxs.where(region_id: @region.id) if @region.present?
  end

  def destroy
    user = current_user.nil? ? nil : current_user
    msx = MachineScoreXref.find(params[:id])
    us = UserSubmission.find_by(machine_score_xref_id: msx.id)

    if user && (user.id == msx.user_id)
      us&.update(deleted_at: Time.now)
      msx.destroy
    end

    head :ok
  end

  def update
    msx = MachineScoreXref.find(params[:id])
    return head :ok unless current_user.id == msx.user_id

    score = params[:score].to_s.gsub(/[^0-9]/, "")

    return if score.to_i.zero?

    msx.update_score_and_submission(score)

    head :ok
  rescue RangeError
    render json: { errors: SCORE_TOO_LARGE }, status: :unprocessable_content
  end
end
