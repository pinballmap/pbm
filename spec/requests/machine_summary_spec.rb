require 'spec_helper'

describe 'machine summary on machine pages', type: :request do
  def summary
    Nokogiri::HTML(response.body).at('#machine_summary')
  end

  before do
    group = FactoryBot.create(:machine_group, name: 'Godzilla')
    @pro = FactoryBot.create(:machine, name: 'Godzilla (Pro)', manufacturer: 'Stern', year: 2021, machine_type: 'ss', machine_display: 'lcd', machine_group: group, opdb_id: 'GweeP-MW9Wd', opdb_img: 'https://img.opdb.org/godzilla.jpg', opdb_img_width: 640, opdb_img_height: 480, lmx_count: 3)
    @premium = FactoryBot.create(:machine, name: 'Godzilla (Premium)', manufacturer: 'Stern', year: 2021, machine_group: group, lmx_count: 1)
    @popular = FactoryBot.create(:machine, name: 'Jaws', machine_group: nil, lmx_count: 10)
    @rare = FactoryBot.create(:machine, name: 'Rare', machine_group: nil, lmx_count: 2)

    portland = Array.new(2) { |i| FactoryBot.create(:location, name: "PDX #{i}", city: 'Portland', state: 'OR') }
    paris = Array.new(2) { |i| FactoryBot.create(:location, name: "Paris #{i}", city: 'Paris', state: nil, country: 'FR') }
    lonely = FactoryBot.create(:location, name: 'Lonely', city: 'Salem', state: 'OR')
    (portland + paris).each { |l| FactoryBot.create(:location_machine_xref, location: l, machine: @pro) }
    FactoryBot.create(:location_machine_xref, location: portland.first, machine: @premium)
    FactoryBot.create(:location_machine_xref, location: lonely, machine: @premium, created_at: 1.minute.from_now)

    FactoryBot.create(:user_machine_xref, machine: @pro)
    FactoryBot.create(:user_machine_xref, machine: @premium)
    FactoryBot.create(:machine_score_xref, machine_id: @pro.id, location_machine_xref: LocationMachineXref.first)
  end

  it 'renders machine info, rank, versions, cities and counts into the initial HTML' do
    get '/map', params: { by_machine_id: @premium.id }

    expect(summary.at('h1').text).to eq('Godzilla')
    expect(summary.at('.machine_summary_details').text).to eq('Stern · 2021 · Solid state · LCD display')
    expect(summary.at('.machine_summary_rank').text).to eq('#2 most common machine on Pinball Map')
    img = summary.at('img.machine_summary_img')
    expect(img['src']).to eq('https://img.opdb.org/godzilla.jpg')
    expect([ img['width'], img['height'] ]).to eq(%w[640 480])
    expect(summary.css('a').map { |a| [ a.text, a['href'] ] }).to include(
      [ 'Pro', "/map?by_machine_single_id=#{@pro.id}" ],
      [ 'Premium', "/map?by_machine_single_id=#{@premium.id}" ],
      [ 'Paris, FR (2)', "/map?by_city_no_state=Paris&by_country=FR&by_machine_id=#{@pro.id}" ],
      [ 'Portland, OR (2)', "/map?by_city_name=Portland&by_state_name=OR&by_machine_id=#{@pro.id}" ],
      [ 'Lonely', "/map?by_location_id=#{LocationMachineXref.last.location_id}" ]
    )
    expect(summary.text).not_to include('Salem, OR (')
    expect(summary.text).to include("On 2 players' life lists · 1 score logged")
    expect(summary.at('a[href="https://api.matchplay.events/opdb/entries/GweeP-MW9Wd"]')).to be_present
    expect(Nokogiri::HTML(response.body).at('meta[property="og:image"]')['content']).to eq('https://img.opdb.org/godzilla.jpg')
  end

  it 'is also rendered atop the map results' do
    get '/map_location_data', params: { by_machine_id: [ @pro.id ] }, xhr: true

    expect(summary.at('h1').text).to eq('Godzilla')
    expect(response.body).to include('5 locations')
  end

  it 'scopes a single version page to that version' do
    get '/map', params: { by_machine_single_id: @premium.id }

    expect(summary.at('h1').text).to eq('Godzilla (Premium)')
    expect(summary.at('.machine_summary_details').text).to eq('Stern · 2021')
    expect(summary.at('.machine_summary_rank').text).to eq('Godzilla is the #2 most common machine on Pinball Map')
    expect(summary.at('img.machine_summary_img')['src']).to eq('https://img.opdb.org/godzilla.jpg')
    links = summary.css('a').map { |a| [ a.text, a['href'] ] }
    expect(links).to include(
      [ 'All', "/map?by_machine_id=#{@pro.id}" ],
      [ 'Pro', "/map?by_machine_single_id=#{@pro.id}" ],
      [ 'Lonely', "/map?by_location_id=#{LocationMachineXref.last.location_id}" ]
    )
    expect(links.map(&:first)).not_to include('Premium')
    expect(summary.text).not_to include('Most found in')
    expect(summary.text).to include("On 1 player's life list")
    expect(summary.text).not_to include('score logged')
    expect(Nokogiri::HTML(response.body).at('meta[property="og:image"]')['content']).to eq('https://img.opdb.org/godzilla.jpg')

    get '/map_location_data', params: { by_machine_single_id: [ @pro.id ] }, xhr: true

    expect(summary.at('h1').text).to eq('Godzilla (Pro)')
    expect(summary.css('a').map { |a| [ a.text, a['href'] ] }).to include(
      [ 'Portland, OR (2)', "/map?by_city_name=Portland&by_state_name=OR&by_machine_single_id=#{@pro.id}" ],
      [ 'Premium', "/map?by_machine_single_id=#{@premium.id}" ]
    )
    expect(summary.text).to include('1 score logged')
  end

  it 'skips sections with no data' do
    get '/map', params: { by_machine_id: @rare.id }

    expect(summary.at('h1').text).to eq('Rare')
    expect(summary.at('img')).to be_nil
    expect(summary.at('.machine_summary_details')).to be_nil
    expect(summary.at('.machine_summary_rank').text).to eq('#3 most common machine on Pinball Map')
    expect(summary.text).not_to include('Versions', 'Most found in', 'Last added', 'life list', 'Find machine tips')
  end

  it 'is not shown with other filters or on location pages' do
    get '/map', params: { by_machine_id: @pro.id, by_type_id: [ 1 ] }
    expect(summary).to be_nil

    get '/map', params: { by_location_id: Location.first.id }
    expect(summary).to be_nil
  end
end
