require 'spec_helper'

describe 'sign up spam checks', type: :request do
  include ActiveSupport::Testing::TimeHelpers

  around(:each) do |example|
    ActionController::Base.allow_forgery_protection = true
    example.run
  ensure
    ActionController::Base.allow_forgery_protection = false
  end

  let(:browser_ua) { { 'User-Agent' => 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/150.0.0.0 Safari/537.36' } }
  let(:sign_up) { { security_question: 'pinball', user: { username: 'newbie', email: 'newbie@bar.test', password: 'password1', password_confirmation: 'password1' } } }

  def hidden_fields
    Nokogiri::HTML(response.body).css('#login input').select { |input| %w[authenticity_token spam_check_token pbm_extra].include?(input['name']) }.to_h { |input| [ input['name'], input['value'].to_s ] }
  end

  def load_form
    get '/users/join', headers: browser_ua
    hidden_fields
  end

  def submit(fields, after: 10.seconds)
    travel(after) { post '/users', params: sign_up.merge(fields), headers: browser_ua }
  end

  it 'creates one unconfirmed user and redirects' do
    fields = load_form
    expect(fields.keys).to contain_exactly('authenticity_token', 'spam_check_token', 'pbm_extra')

    expect { submit(fields) }.to change(User, :count).by(1)
    expect(response).to redirect_to(root_path)
    expect(User.last).to_not be_confirmed
  end

  it 'rejects a direct post that never loaded the form' do
    expect { submit({}) }.to_not change(User, :count)
    expect(response.body).to include('The form expired')
  end

  it 'rejects a bad CSRF token, and the page it returns can be resubmitted' do
    fields = load_form
    expect { submit(fields.merge('authenticity_token' => 'nope')) }.to_not change(User, :count)
    expect(response.body).to include('The form expired', 'newbie@bar.test')

    fields = hidden_fields
    expect { submit(fields, after: 20.seconds) }.to change(User, :count).by(1)
  end

  it 'rejects a missing form token, a fast submit and a filled honeypot' do
    fields = load_form

    expect { submit(fields.except('spam_check_token')) }.to_not change(User, :count)
    expect(response.body).to include('The form expired')

    expect { submit(fields, after: 1.second) }.to_not change(User, :count)
    expect(response.body).to include('submitted too quickly')

    expect { submit(fields.merge('pbm_extra' => 'https://spam.test')) }.to_not change(User, :count)
    expect(response.body).to include('Our spam check blocked your sign up')
  end

  it 'rejects a wrong security answer' do
    fields = load_form
    expect { submit(fields.merge(security_question: 'dunno')) }.to_not change(User, :count)
    expect(response.body).to include('You failed the security test')
  end

  it 'shows validation errors' do
    FactoryBot.create(:user, username: 'newbie', email: 'other@bar.test')
    fields = load_form
    expect { submit(fields) }.to_not change(User, :count)
    expect(response.body).to include('Username has already been taken')
  end

  it 'rate limits before creating a user' do
    fields = load_form
    allow(Rails.cache).to receive(:increment).and_call_original
    allow(Rails.cache).to receive(:increment).with(/registrations_create/, any_args).and_return(31)

    expect { submit(fields) }.to_not change(User, :count)
    expect(response).to have_http_status(:too_many_requests)
  end
end
