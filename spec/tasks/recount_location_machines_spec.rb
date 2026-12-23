require 'spec_helper'

describe 'recount_location_machines rake task' do
  before(:all) do
    Rails.application.load_tasks
  end

  def run_task
    Rake::Task['recount_location_machines'].reenable
    Rake::Task['recount_location_machines'].invoke
  end

  it 'corrects wrong counts, ignoring removed machines, and leaves right ones alone' do
    wrong = FactoryBot.create(:location)
    empty = FactoryBot.create(:location)
    right = FactoryBot.create(:location)
    FactoryBot.create(:location_machine_xref, location: wrong)
    FactoryBot.create(:location_machine_xref, location: wrong).update_columns(deleted_at: Time.current)
    FactoryBot.create(:location_machine_xref, location: right)
    wrong.update_columns(machine_count: 0)
    empty.update_columns(machine_count: 5)

    expect { run_task }.to output(/on 2 locations/).to_stdout

    expect(wrong.reload.machine_count).to eq(1)
    expect(empty.reload.machine_count).to eq(0)
    expect(right.reload.machine_count).to eq(1)
  end
end
