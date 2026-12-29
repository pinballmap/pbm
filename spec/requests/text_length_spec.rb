require 'spec_helper'

describe 'text length limits', type: :request do
  before(:each) do
    @region = FactoryBot.create(:region, name: 'portland')
    @location = FactoryBot.create(:location, region: @region)
    @machine = FactoryBot.create(:machine)
    @user = FactoryBot.create(:user, username: 'ssw', email: 'foo@bar.test', authentication_token: '1G8_s7P-V-4MGojaKD7a')
    @auth = { user_email: 'foo@bar.test', user_token: '1G8_s7P-V-4MGojaKD7a' }
  end

  def errors
    JSON.parse(response.body)['errors']
  end

  describe 'machine comments' do
    let(:long) { 'a' * 1501 }

    it 'does not add the machine when its comment is too long' do
      expect { post '/api/v1/location_machine_xrefs.json', params: @auth.merge(machine_id: @machine.id, location_id: @location.id, condition: long) }.to_not change(LocationMachineXref, :count)
      expect(errors).to eq(MachineCondition::COMMENT_TOO_LONG_MSG)
    end

    it 'rejects long comments and edits, and leaves the old comment alone' do
      lmx = FactoryBot.create(:location_machine_xref, location: @location, machine: @machine)
      lmx.update_condition('fine', user_id: @user.id)
      condition = lmx.machine_conditions.first

      put "/api/v1/location_machine_xrefs/#{lmx.id}.json", params: @auth.merge(condition: long)
      expect(errors).to eq(MachineCondition::COMMENT_TOO_LONG_MSG)

      put "/api/v1/machine_conditions/#{condition.id}.json", params: @auth.merge(comment: long)
      expect(errors).to eq(MachineCondition::COMMENT_TOO_LONG_MSG)

      expect(MachineCondition.pluck(:comment)).to eq([ 'fine' ])
      expect(UserSubmission.find_by(machine_condition_id: condition.id).comment).to eq('fine')
    end

    it 'accepts a comment at the limit' do
      post '/api/v1/location_machine_xrefs.json', params: @auth.merge(machine_id: @machine.id, location_id: @location.id, condition: 'a' * 1500)
      expect(MachineCondition.last.comment.length).to eq(1500)
    end
  end

  describe 'suggested locations' do
    it 'rejects long fields without saving or emailing' do
      params = @auth.merge(region_id: @region.id, location_name: 'a' * 256, location_street: 'street', location_machines: 'foo', location_comments: 'b' * 1001)

      expect { post '/api/v1/locations/suggest.json', params: params }.to_not have_enqueued_job
      expect(errors).to eq('Name is too long (maximum is 255 characters), Comments is too long (maximum is 1000 characters)')
      expect(SuggestedLocation.count).to eq(0)
      expect(UserSubmission.where(submission_type: UserSubmission::SUGGEST_LOCATION_TYPE).count).to eq(0)
    end
  end

  it 'only checks text that changed' do
    condition = FactoryBot.create(:machine_condition, comment: 'ok', location_machine_xref: FactoryBot.create(:location_machine_xref, location: @location, machine: @machine))
    condition.update_column(:comment, 'a' * 2500)
    expect(condition.reload).to be_valid
  end

  it 'limits the planned use on API token requests' do
    expect(ApiToken.new(user: @user, requested_use: 'a' * 5001)).to_not be_valid
    expect(ApiToken.new(user: @user, requested_use: 'a' * 5000)).to be_valid
  end
end
