class AdminMailer < ApplicationMailer
  def send_weekly_digest_global
    @machines_count = params[:machines_count]
    @locations_count = params[:locations_count]
    @machineless_locations = params[:machineless_locations]
    @suggested_locations_count = params[:suggested_locations_count]
    @locations_added_count = params[:locations_added_count]
    @locations_deleted_count = params[:locations_deleted_count]
    @machine_comments_count = params[:machine_comments_count]
    @machines_added_count = params[:machines_added_count]
    @machines_removed_count = params[:machines_removed_count]
    @pictures_added_count = params[:pictures_added_count]
    @pictures_removed_count = params[:pictures_removed_count]
    @contact_messages_count = params[:contact_messages_count]
    @scores_added_count = params[:scores_added_count]
    @scores_deleted_count = params[:scores_deleted_count]
    @machine_comments_deleted_count = params[:machine_comments_deleted_count]
    @location_metadata_count = params[:location_metadata_count]
    @locations_confirmed_count = params[:locations_confirmed_count]
    @ic_toggles_count = params[:ic_toggles_count]
    @life_list_machines_added_count = params[:life_list_machines_added_count]
    @locations_saved_count = params[:locations_saved_count]
    @user_submissions_count = params[:user_submissions_count]
    @new_users_count = params[:new_users_count]

    mail(to: params[:user], subject: "Pinball Map - Weekly admin global digest - #{Date.today.strftime('%m/%d/%Y')}")
  end

  def send_weekly_digest_region
    @region_name = params[:region_name]
    @machines_count = params[:machines_count]
    @locations_count = params[:locations_count]
    @contact_messages_count = params[:contact_messages_count]
    @machineless_locations = params[:machineless_locations]
    @suggested_locations = params[:suggested_locations]
    @suggested_locations_count = params[:suggested_locations_count]
    @locations_added_count = params[:locations_added_count]
    @locations_deleted_count = params[:locations_deleted_count]
    @machine_comments_count = params[:machine_comments_count]
    @machines_added_count = params[:machines_added_count]
    @machines_removed_count = params[:machines_removed_count]
    @pictures_added_count = params[:pictures_added_count]
    @pictures_removed_count = params[:pictures_removed_count]
    @scores_added_count = params[:scores_added_count]
    @location_metadata_count = params[:location_metadata_count]
    @locations_confirmed_count = params[:locations_confirmed_count]
    @ic_toggles_count = params[:ic_toggles_count]
    @user_submissions_count = params[:user_submissions_count]

    mail(to: params[:email_to], subject: params[:email_subject])
  end

  def send_admin_notification
    @name = params[:name]
    @email = params[:email]
    @message = params[:message]
    @user_info = params[:user_info]
    @user_name = params[:user_name]
    @user_email = params[:user_email]
    @remote_ip = params[:remote_ip]
    @headers = params[:headers]
    @user_agent = params[:user_agent]

    mail(to: params[:to_users], reply_to: params[:user_email] || params[:email], cc: params[:cc_users], subject: params[:subject])
  end

  def send_daily_digest_region
    @machine_comments        = params[:machine_comments]
    @machine_additions       = params[:machine_additions]
    @machine_removals        = params[:machine_removals]
    @pictures_added          = params[:pictures_added]
    @location_metadata       = params[:location_metadata]
    @new_user_activity       = params[:new_user_activity]
    @region_name             = params[:region_name]
    @machine_comments_count  = params[:machine_comments_count]
    @machine_removals_count  = params[:machine_removals_count]
    @pictures_added_count    = params[:pictures_added_count]
    @location_metadata_count = params[:location_metadata_count]
    @machines_added_count    = params[:machines_added_count]
    @scores_added_count      = params[:scores_added_count]
    mail(to: params[:email_to], subject: params[:email_subject])
  end

  def send_daily_digest_global
    @machine_comments        = params[:machine_comments]
    @machine_additions       = params[:machine_additions]
    @machine_removals        = params[:machine_removals]
    @pictures_added          = params[:pictures_added]
    @location_metadata       = params[:location_metadata]
    @remove_and_readd        = params[:remove_and_readd]
    @new_user_activity       = params[:new_user_activity]
    @proxy_machine_additions = params[:proxy_machine_additions]
    @proxy_machine_comments  = params[:proxy_machine_comments]
    @for_sale_comments       = params[:for_sale_comments]
    @machine_comments_count  = params[:machine_comments_count]
    @machine_removals_count  = params[:machine_removals_count]
    @pictures_added_count    = params[:pictures_added_count]
    @location_metadata_count = params[:location_metadata_count]
    @machines_added_count    = params[:machines_added_count]
    @scores_added_count      = params[:scores_added_count]
    mail(to: params[:user], subject: "Pinball Map - Daily global activity digest - #{(Date.today - 1.day).strftime('%m/%d/%Y')}")
  end

  def send_duplicate_locations_report
    @name_city_dupes = params[:name_city_dupes]
    @lat_zip_dupes = params[:lat_zip_dupes]
    mail(to: params[:user], subject: "Pinball Map - Duplicate locations report - #{Date.today.strftime('%m/%d/%Y')}")
  end

  def send_new_location_notification
    @location_name = params[:location_name]
    @location_street = params[:location_street]
    @location_city = params[:location_city]
    @location_state = params[:location_state]
    @location_zip = params[:location_zip]
    @location_country = params[:location_country]
    @location_phone = params[:location_phone]
    @location_website = params[:location_website]
    @location_type = params[:location_type]
    @operator = params[:operator]
    @location_all_ages = params[:location_all_ages]
    @location_payment_type = params[:location_payment_type]
    @location_comments = params[:location_comments]
    @location_machines = params[:location_machines]
    @admin_notes = params[:admin_notes]
    @place_id = params[:place_id]
    @remote_ip = params[:remote_ip]
    @headers = params[:headers]
    @user_agent = params[:user_agent]
    @user_info = params[:user_info]

    mail(to: params[:to_users], reply_to: params[:user_email], cc: params[:cc_users], subject: params[:subject])
  end

  def send_api_token_request_notification
    @user_email = params[:user_email]
    @requested_use = params[:requested_use]
    @prior_revoked_count = params[:prior_revoked_count].to_i
    @prior_denied_count = params[:prior_denied_count].to_i

    mail(to: params[:to_users], reply_to: params[:user_email], cc: params[:cc_users], subject: params[:subject])
  end

  def send_api_token_approved
    @token = params[:token]

    mail(to: params[:to_users], subject: "Pinball Map - Your API token request has been approved")
  end

  def send_api_token_denied
    mail(to: params[:to_users], subject: "Pinball Map - Your API token request was not approved")
  end
end
