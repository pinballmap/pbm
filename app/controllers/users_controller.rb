class UsersController < ApplicationController
  rate_limit to: 20, within: 1.minute, only: :profile, name: "users_profile"
  before_action :authenticate_user!, only: %i[toggle_fave_location update_user_flag]

  def fave_locations
    @user = User.find(params[:id])
  end

  def toggle_fave_location
    user = current_user
    location = Location.find(params[:location_id])

    faves = UserFaveLocation.where(user: user, location: location)
    if faves.exists?
      faves.destroy_all
    else
      begin
        UserFaveLocation.create(user: user, location: location)
      rescue ActiveRecord::RecordNotUnique
        nil
      end
    end

    render json: { faved: faves.exists?, fave_count: location.reload.fave_count }
  end

  def profile
    search_param = params[:id]

    @user = search_param.to_i.to_s == search_param ? User.find_by(id: search_param) : User.find_by_username(search_param)
    raise ActiveRecord::RecordNotFound unless @user

    @life_list_stats = @user.profile_life_list_stats
    @edited_locations = @user.profile_list_of_edited_locations
    if current_user&.id == @user.id
      @user_machine_ids = @user.user_machine_xrefs.pluck(:machine_id)
      @all_machines = Machine.select_option_data([], @user_machine_ids)
    end
  end

  def update_user_flag
    user = current_user
    user.flag = params[:user_flag]
    user.save
  end

  def render_user_flag
    render partial: "users/render_user_flag", locals: { user: User.find(params[:id]) }
  end
end
