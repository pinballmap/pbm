require 'spec_helper'

describe 'contact form spam checks', type: :request do
  include ActiveSupport::Testing::TimeHelpers
  include Warden::Test::Helpers

  around(:each) do |example|
    ActionController::Base.allow_forgery_protection = true
    example.run
  ensure
    ActionController::Base.allow_forgery_protection = false
  end

  before(:each) do
    FactoryBot.create(:region, name: 'portland', full_name: 'Portland')
  end

  let(:browser_ua) { { 'User-Agent' => 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/150.0.0.0 Safari/537.36' } }
  let(:message) { { contact_name: 'foo', contact_email: 'foo@bar.test', contact_msg: 'baz', security_question: 'pinball' } }

  # Loads the form and returns its hidden fields, as a browser would submit them
  def load_form(path = '/contact')
    get path, headers: browser_ua
    Nokogiri::HTML(response.body).css('#contact_maker input').select { |input| %w[authenticity_token spam_check_token pbm_extra].include?(input['name']) }.to_h { |input| [ input['name'], input['value'].to_s ] }
  end

  def submit(fields, path: '/contact_sent', after: 10.seconds)
    travel(after) { post path, params: message.merge(fields), headers: browser_ua }
  end

  { '/contact' => '/contact_sent', '/portland/about' => '/portland/contact_sent' }.each do |form_path, sent_path|
    it "sends a message submitted from #{form_path}" do
      fields = load_form(form_path)
      expect(fields.keys).to contain_exactly('authenticity_token', 'spam_check_token', 'pbm_extra')

      expect { submit(fields, path: sent_path) }.to have_enqueued_job(ActionMailer::MailDeliveryJob).once
      expect(response.body).to include('Thanks for contacting us')
    end
  end

  it 'rejects a direct post that never loaded the form' do
    expect { submit({}) }.to_not have_enqueued_job
    expect(response.body).to include('the form expired')
  end

  it 'rejects a bad CSRF token' do
    fields = load_form
    expect { submit(fields.merge('authenticity_token' => 'nope')) }.to_not have_enqueued_job
    expect(response.body).to include('the form expired')
  end

  it 'rejects a missing or forged form token' do
    fields = load_form
    expect { submit(fields.except('spam_check_token')) }.to_not have_enqueued_job
    expect { submit(fields.merge('spam_check_token' => '12345')) }.to_not have_enqueued_job
    expect(response.body).to include('the form expired')
  end

  it 'rejects a form token that is over a day old' do
    fields = load_form
    expect { submit(fields, after: 25.hours) }.to_not have_enqueued_job
    expect(response.body).to include('the form expired')
  end

  it 'rejects a form submitted too quickly' do
    fields = load_form
    expect { submit(fields, after: 1.second) }.to_not have_enqueued_job
    expect(response.body).to include('submitted too quickly')
  end

  it 'rejects a filled honeypot and says so' do
    fields = load_form
    expect { submit(fields.merge('pbm_extra' => 'https://spam.test')) }.to_not have_enqueued_job
    expect(response.body).to include('our spam check blocked it')
  end

  it 'skips the checks when logged in, even with a stale CSRF token' do
    user = FactoryBot.create(:user, username: 'ssw', email: 'yeah@ok.test')
    login_as(user, scope: :user)

    expect(load_form.keys).to contain_exactly('authenticity_token')
    expect { post '/contact_sent', params: { contact_msg: 'baz', authenticity_token: 'stale' }, headers: browser_ua }.to have_enqueued_job(ActionMailer::MailDeliveryJob).once
    expect(UserSubmission.last.user_id).to eq(user.id)
  end
end
