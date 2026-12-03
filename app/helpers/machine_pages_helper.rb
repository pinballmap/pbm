module MachinePagesHelper
  # Returns [machine, version_only]; version_only is a single version of a grouped machine
  def machine_summary_target(params)
    return nil if @region

    # The map JS sends ungrouped machines as by_machine_single_id, which shows the same results
    key = %i[by_machine_id by_machine_single_id].find { |k| params[k].present? }
    return nil unless key

    ids = Array(params[key]).compact_blank
    return nil unless ids.size == 1
    return nil if (MapsController::MAP_FILTER_PARAMS + [ :by_machine_year ] - [ key ]).any? { |k| params[k].present? }

    machine = Machine.find_by(id: ids.first)
    return nil if machine.nil?

    [ machine, key == :by_machine_single_id && machine.machine_group_id.present? ]
  end

  def machine_page_title(machine, version_only: false)
    "#{version_only ? machine.name : machine_page_name(machine)} - Where to Play - Pinball Map"
  end

  def machine_page_canonical_ids(machines)
    group_ids = machines.filter_map(&:machine_group_id).uniq
    group_min_ids = group_ids.empty? ? {} : Machine.where(machine_group_id: group_ids).group(:machine_group_id).minimum(:id)
    machines.to_h { |m| [ m.id, m.machine_group_id ? group_min_ids[m.machine_group_id] : m.id ] }
  end

  def machine_page_description(machine, version_only: false)
    group = machine.all_machines_in_machine_group.sort_by(&:id)
    machines = version_only ? [ machine ] : group
    group_name = machine_page_name(machine)
    oldest = machines.min_by { |m| m.year || Float::INFINITY }
    location_count = LocationMachineXref.where(machine_id: machines.map(&:id)).distinct.count(:location_id)

    desc = "Where to play #{version_only ? machine.name : group_name}#{oldest.year_and_manufacturer} pinball. "
    desc += location_count.zero? ? "It isn't currently listed at any locations on Pinball Map." : "Pinball Map lists it at #{number_with_delimiter(location_count)} #{'location'.pluralize(location_count)}."
    if group.size > 1
      versions = (version_only ? group - [ machine ] : group).map { |m| machine_version_label(m, group_name) }
      desc += " #{version_only ? 'Other versions' : 'Versions'}: #{versions.compact_blank.join(', ')}."
    end
    desc
  end

  MACHINE_TYPE_LABELS = { "em" => "Electro-mechanical", "me" => "Mechanical", "ss" => "Solid state" }.freeze
  MACHINE_DISPLAY_LABELS = {
    "alphanumeric" => "Alphanumeric display", "cga" => "CGA display", "dmd" => "Dot matrix display",
    "lcd" => "LCD display", "lights" => "Backglass lights", "reels" => "Score reels"
  }.freeze

  def machine_summary(machine, version_only: false)
    group = machine.all_machines_in_machine_group.sort_by(&:id)
    machines = version_only ? [ machine ] : group
    group_name = machine_page_name(machine)
    oldest = machines.min_by { |m| m.year || Float::INFINITY }
    ids = machines.map(&:id)

    {
      name: version_only ? machine.name : group_name,
      group_name: group_name,
      version_only: version_only,
      machine_id: machine.id,
      canonical_id: group.first.id,
      image_machine: ([ machine ] + group).find { |m| m.opdb_img.present? },
      opdb_id: ([ machine ] + group).find { |m| m.opdb_id.present? }&.opdb_id,
      details: [ oldest.manufacturer, oldest.year, MACHINE_TYPE_LABELS[oldest.machine_type], MACHINE_DISPLAY_LABELS[oldest.machine_display] ].compact_blank,
      versions: group.size > 1 ? group.map { |m| [ machine_version_label(m, group_name).presence || m.name, m.id ] } : [],
      in_my_life_list: current_user && UserMachineXref.where(user: current_user, machine_id: ids).exists?
    }.merge(Rails.cache.fetch([ "machine_summary_stats", ids ], expires_in: 1.hour) { machine_summary_stats(ids, group.sum(&:lmx_count)) })
  end

  private

  def machine_page_name(machine)
    machine.machine_group&.name || machine.name
  end

  def machine_version_label(machine, group_name)
    machine.name.start_with?(group_name) ? machine.name.delete_prefix(group_name).strip.delete_prefix("(").delete_suffix(")") : machine.name
  end

  def machine_summary_stats(ids, group_lmx_count)
    lmxs = LocationMachineXref.where(machine_id: ids)
    last_lmx = lmxs.where.not(created_at: nil).order(created_at: :desc).includes(:location).first

    {
      rank: machine_rank(group_lmx_count),
      top_cities: lmxs.joins(:location)
        .group("locations.city", "locations.state", "locations.country")
        .having("COUNT(DISTINCT locations.id) > 1")
        .order(Arel.sql("COUNT(DISTINCT locations.id) DESC, locations.city"))
        .limit(5)
        .pluck("locations.city", "locations.state", "locations.country", Arel.sql("COUNT(DISTINCT locations.id)")),
      last_added: last_lmx&.location && { location_id: last_lmx.location_id, name: last_lmx.location.name, city: last_lmx.location.city, state: last_lmx.location.state, at: last_lmx.created_at },
      life_list_count: UserMachineXref.where(machine_id: ids).distinct.count(:user_id),
      score_count: MachineScoreXref.where(machine_id: ids).count
    }
  end

  # Versions in a machine group share one rank
  def machine_rank(lmx_count)
    return nil unless lmx_count.positive?

    sql = <<~SQL
      SELECT COUNT(*) + 1 FROM (
        SELECT SUM(lmx_count) AS total FROM machines
        GROUP BY COALESCE('g' || machine_group_id, 'm' || id)
      ) totals WHERE total > ?
    SQL
    Machine.connection.select_value(Machine.sanitize_sql_array([ sql, lmx_count ]))
  end
end
