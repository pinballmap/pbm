require 'spec_helper'

describe 'admin exports', type: :request do
  include Warden::Test::Helpers

  before(:each) do
    @region = FactoryBot.create(:region, name: 'chicago')
    mapper = FactoryBot.create(:user, username: 'mapper', email: 'mapper@bar.test', authentication_token: 'sekrit-token')
    FactoryBot.create(:location, region: @region, last_updated_by_user: mapper)
  end

  after(:each) { Warden.test_reset! }

  def export_as(user)
    login_as(user, scope: :user)
    post '/admin/location/export', params: {
      csv: '1', all: true, send_data: true, csv_options: { encoding_to: '', generator: { col_sep: ',' } },
      schema: { only: [ 'name' ], include: { last_updated_by_user: { only: %w[username email authentication_token] } } }
    }
    expect(response).to be_successful
    response.body
  end

  it 'gives region admins usernames but not emails or tokens' do
    csv = export_as(FactoryBot.create(:user, region: @region))

    expect(csv).to include('mapper')
    expect(csv).to_not include('mapper@bar.test')
    expect(csv).to_not include('sekrit-token')
  end

  it 'gives super admins emails but not tokens' do
    csv = export_as(FactoryBot.create(:user, region: @region, is_super_admin: true))

    expect(csv).to include('mapper@bar.test')
    expect(csv).to_not include('sekrit-token')
  end
end
