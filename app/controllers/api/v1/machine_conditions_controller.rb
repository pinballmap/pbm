module Api
  module V1
    class MachineConditionsController < BaseController
      skip_before_action :verify_authenticity_token
      before_action :allow_cors
      rate_limit to: 50, within: 5.minutes, by: :api_token_rate_limit_key, only: :update, name: "api_machine_conditions_update"

      api :PUT, "/api/v1/machine_conditions/:id.json", "Update attributes on a machine condition"
      param :id, Integer, desc: "ID of the machine condition you want to update", required: true
      param :comment, String, desc: "Updated condition (max #{MachineCondition::MAX_COMMENT_LENGTH} characters)", required: true
      formats [ "json" ]
      def update
        machine_condition = MachineCondition.find(params[:id])
        us = UserSubmission.find_by(machine_condition_id: machine_condition[:id])

        return unless (user = require_api_user)

        if machine_condition.user == user
          return return_response(MachineCondition::COMMENT_TOO_LONG_MSG, "errors") if MachineCondition.comment_too_long?(params[:comment])

          machine_condition.update({ comment: params[:comment] })

          if us
            us.comment = params[:comment]
            us.submission = "#{us.user_name} commented on #{us.machine_name} at #{us.location_name} in #{us.city_name}. They said: #{params[:comment]}" if us.user_name.present? && us.machine_name.present? && us.location_name.present? && us.city_name.present?
            us.save
          end

          return_response("Successfully updated machine condition", "machine_condition")
        else
          return_response("You can only update machine conditions that you own", "errors")
        end
      rescue ActiveRecord::RecordNotFound
        return_response("Failed to find machine condition", "errors")
      end

      api :DESTROY, "/api/v1/machine_conditions/:id.json", "Destroy a single machine condition"
      param :id, String, desc: "ID of the machine condition you want to destroy", required: true
      def destroy
        machine_condition = MachineCondition.find(params[:id])
        us = UserSubmission.find_by(machine_condition_id: machine_condition[:id])

        return unless (user = require_api_user)

        if machine_condition.user == user
          machine_condition.destroy
          us&.update(deleted_at: Time.now)
          return_response("Successfully removed machine condition", "machine_condition")
        else
          return_response("You can only delete machine conditions that you own", "errors")
        end
      rescue ActiveRecord::RecordNotFound
        return_response("Failed to find machine condition", "errors")
      end
    end
  end
end
