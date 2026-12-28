require "json"
class Machine < ApplicationRecord
  include WordSearchable

  has_paper_trail
  belongs_to :location_machine_xref, optional: true
  belongs_to :machine_group, optional: true
  has_many :machine_score_xref

  validates_presence_of :name

  def name_and_year
    name + year_and_manufacturer
  end

  def year_and_manufacturer
    (year.blank? && manufacturer.blank? ? "" : " (#{[ manufacturer, year ].reject(&:blank?).join(', ')})")
  end

  MOBILE_CACHE_KEY = "api/v1/machines/no_details"
  MOBILE_CACHE_KEY_WITH_LMX_COUNT = "api/v1/machines/no_details/lmx_count"

  before_destroy do |record|
    MachineScoreXref.where("location_machine_xref_id in (select id from location_machine_xrefs where machine_id = #{record.id})").destroy_all
    # Already subtracted from machine_count when they were removed, so skip the counter cache
    LocationMachineXref.unscoped.where(machine_id: record.id).where.not(deleted_at: nil).delete_all
    LocationMachineXref.where(machine_id: record.id).each do |lmx|
      lmx.destroy(force: true)
    end
    Status.where(status_type: "machines").update({ updated_at: Time.current })
  end

  before_save do
    Status.where(status_type: "machines").update({ updated_at: Time.current })
  end

  after_commit -> { Rails.cache.delete(MOBILE_CACHE_KEY); Rails.cache.delete(MOBILE_CACHE_KEY_WITH_LMX_COUNT) }

  def massaged_name
    name.sub(/^the /i, "")
  end

  SORT_OPTIONS = %w[alphabetical year_newest year_oldest rarest most_common manufacturer not_in_life_list].freeze

  # Lists the most common model of a title first, since users who can't tell models apart tend to pick the first one
  def picker_sort_key
    title = massaged_name.sub(/\s+\(.*/, "").downcase
    [ title, year.to_i, -lmx_count, massaged_name ]
  end

  def self.sort_key(machine, sort, life_list_machine_ids = Set.new, picker: false)
    name_key = picker ? machine.picker_sort_key : [ machine.massaged_name.downcase ]

    case sort
    when "year_newest"
      [ -machine.year.to_i, *name_key ]
    when "year_oldest"
      [ machine.year.to_i, *name_key ]
    when "rarest"
      [ machine.lmx_count, *name_key ]
    when "most_common"
      [ -machine.lmx_count, *name_key ]
    when "manufacturer"
      [ machine.manufacturer.to_s, *name_key ]
    when "not_in_life_list"
      [ life_list_machine_ids.include?(machine.id) ? 1 : 0, *name_key ]
    else
      name_key
    end
  end

  # Builds [text, value, html_attrs] triples for options_for_select, with data
  # attributes a select2 `sorter` can read to re-sort client-side without a round trip.
  def self.select_option_data(selected_ids = [], disabled_ids = [])
    selected_ids = Array(selected_ids).map(&:to_s)
    disabled_ids = Array(disabled_ids).map(&:to_s)
    Machine.all.sort_by(&:picker_sort_key).map.with_index(1) do |m, alphabetical_rank|
      [
        m.name_and_year,
        m.id,
        {
          selected: selected_ids.include?(m.id.to_s),
          disabled: disabled_ids.include?(m.id.to_s),
          data: {
            year: m.year,
            manufacturer: m.manufacturer,
            lmx_count: m.lmx_count,
            alphabetical_rank: alphabetical_rank
          }
        }
      ]
    end
  end

  def all_machines_in_machine_group
    machine_group_id ? Machine.where("machine_group_id = ?", machine_group_id).to_a : [ self ]
  end

  def self.top_by_location_count(limit)
    sql = <<~SQL
      SELECT
        COALESCE(MIN(mg.name), MIN(m.name)) AS machine_name,
        (ARRAY_AGG(m.manufacturer ORDER BY m.year ASC NULLS LAST))[1] AS manufacturer,
        MIN(m.year) AS year,
        MIN(m.id) AS id,
        LEFT(MIN(m.opdb_id), 5) AS opdb_id,
        SUM(m.lmx_count) AS machine_count
      FROM machines m LEFT JOIN machine_groups mg ON mg.id = m.machine_group_id
      GROUP BY COALESCE('g' || m.machine_group_id, 'm' || m.id)
      ORDER BY machine_count DESC
      LIMIT ?
    SQL
    connection.exec_query(sanitize_sql_array([ sql, limit.to_i ])).to_a
  end

  def self.top_by_region(region_id, limit)
    sql = <<~SQL
      SELECT
        COALESCE(MIN(mg.name), MIN(m.name)) AS machine_name,
        (ARRAY_AGG(m.manufacturer ORDER BY m.year ASC NULLS LAST))[1] AS manufacturer,
        MIN(m.year) AS year,
        MIN(m.id) AS id,
        COUNT(*) AS machine_count
      FROM location_machine_xrefs lmx
      INNER JOIN locations l ON l.id = lmx.location_id
      INNER JOIN machines m ON m.id = lmx.machine_id
      LEFT JOIN machine_groups mg ON mg.id = m.machine_group_id
      WHERE l.region_id = ? AND lmx.deleted_at IS NULL
      GROUP BY COALESCE('g' || m.machine_group_id, 'm' || m.id)
      ORDER BY machine_count DESC, machine_name
      LIMIT ?
    SQL
    connection.exec_query(sanitize_sql_array([ sql, region_id, limit.to_i ])).to_a
  end

  def self.tag_with_opdb_type_json(opdb_json)
    json = JSON.parse(opdb_json)
    combined_machines = json["machines"] + json["aliases"]
    combined_machines.each do |r|
      m = Machine.find_by_opdb_id(r["opdbId"])
      next unless m

      m.machine_type = r["type"]
      m.machine_display = r["display"]
      m.save
    end
  end

  def self.tag_with_opdb_changelog_json(opdb_json)
    JSON.parse(opdb_json)["data"].each do |r|
      m = Machine.find_by_opdb_id(r["opdbIdDeleted"])
      next unless m

      if r["action"] == "move"
        m.opdb_id = r["opdbIdReplacement"]
      elsif r["action"] == "delete"
        m.opdb_id = ""
      end
      m.save
    end
  end

  def self.tag_with_opdb_image_json(opdb_json)
    json = JSON.parse(opdb_json)
    combined_machines = json["machines"] + json["aliases"]
    combined_machines.each do |r|
      m = Machine.find_by_opdb_id(r["opdbId"])
      next unless m

      primary = r["images"].find { |g| g["primary"] && g["type"] == "backglass" } ||
                r["images"].find { |g| g["primary"] }

      if primary
        m.opdb_img = primary["urls"]["medium"]
        m.opdb_img_height = primary["sizes"]["medium"]["height"]
        m.opdb_img_width = primary["sizes"]["medium"]["width"]
      end
      m.save
    end
  end
end
