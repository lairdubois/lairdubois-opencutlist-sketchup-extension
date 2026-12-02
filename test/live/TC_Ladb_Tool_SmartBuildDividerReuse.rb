# LIVE test : needs a real SketchUp with OpenCutList loaded. Any model can be
# the active one : the fixtures - a caisson, see PARTS - are built in it and
# the model operation they are built in is aborted afterwards : the model is
# left as it was.
#
# What it checks : the reuse_definition option of the Smart Build Divider
# tool (SmartBuildDividerActionHandler#_find_reusable_definition), a divider
# built in the lower compartment of a caisson that already holds a shelf of
# the very same shape, between the same sides :
#  - component : the shelf is a part of its own - the divider is one more
#                occurrence of it, and shares its definition ;
#  - loose     : the shelf is drawn straight into the caisson component -
#                the caisson holds faces of its own, so it is a part of the
#                cutlist too, the one the divider repeats. It must NOT be
#                reused : instancing the caisson inside itself raised
#                "Insertion would result in recursive definition".
#
# Through TestUp : add test/live as a test path, run TC_Ladb_Tool_SmartBuildDividerReuse.
#
# From the Ruby console or the Claude Bridge, without TestUp :
#   load 'test/live/TC_Ladb_Tool_SmartBuildDividerReuse.rb'
#   DividerReuseRegression.run                           # one line per case
require_relative 'hinge_fixture'
begin
  require 'testup/testcase'
rescue LoadError
  # Console / bridge use : the runner below is all there is
end

module DividerReuseRegression

  OCL = Ladb::OpenCutList

  # The parts of the caisson, as boxes [ x0, y0, z0, x1, y1, z1 ] in mm. The
  # bottom and the top run under and over the sides : between them, they
  # would be dividers of the very same shape and neighbourhood, and the
  # divider would reuse them before the shelf.
  PARTS = {
    'SIDE_L' => [ 0, 0, 19, 19, 400, 581 ],
    'SIDE_R' => [ 431, 0, 19, 450, 400, 581 ],
    'BOTTOM' => [ 0, 0, 0, 450, 400, 19 ],
    'TOP' => [ 0, 0, 581, 450, 400, 600 ],
  }
  SHELF = [ 19, 0, 290.5, 431, 400, 309.5 ]

  THICKNESS = 19   # mm, the shelf's

  # Where the divider is built (mm, caisson local) : in the lower
  # compartment, its axis there - the divider is horizontal.
  POINT = [ 225, 200, 150 ]
  NORMAL_3F = [ 0.0, 0.0, 1.0 ]

  CASES = %w[component loose]

  def self.build(model, id)
    # A COMPONENT : the cutlist reads a component holding faces of its own as
    # a part, but hands a group's faces up to its parent.
    definition = model.definitions.add('DIVIDER_REUSE_FIXTURE')
    instances = {}
    parts = id == 'component' ? PARTS.merge('SHELF' => SHELF) : PARTS
    parts.each do |name, box|
      instances[name] = definition.entities.add_instance(HingeFixture.box_definition(model, "DIVIDER_REUSE_FIXTURE_#{name}", box), IDENTITY)
    end
    if id == 'loose'
      x0, y0, z0, x1, y1, z1 = SHELF
      face = definition.entities.add_face([ x0.mm, y0.mm, z0.mm ], [ x1.mm, y0.mm, z0.mm ], [ x1.mm, y1.mm, z0.mm ], [ x0.mm, y1.mm, z0.mm ])
      face.reverse! if face.normal.z < 0
      face.pushpull((z1 - z0).mm)
    end
    instances['caisson'] = model.entities.add_instance(definition, Geom::Transformation.translation(HingeFixture::ORIGIN_OFFSET.map(&:mm)))
    instances
  end

  # Yields the divider handler, its tool selected, the reuse option on, a
  # centered divider of the shelf's thickness, no material.
  def self.with_handler(model)
    tool = OCL::SmartBuildTool.new(current_action: OCL::SmartBuildTool::ACTION_BUILD_DIVIDER)
    [ :notify_success, :notify_warnings, :notify_errors, :notify, :set_root_tooltip, :remove_root_tooltip, :push_cursor, :pop_cursor ].each do |name|
      tool.define_singleton_method(name) { |*_args| }
    end
    model.select_tool(tool)
    begin
      handler = tool.instance_variable_get(:@action_handler)
      raise "no #{OCL::SmartBuildDividerActionHandler.name}" unless handler.is_a?(OCL::SmartBuildDividerActionHandler)
      handler.define_singleton_method(:_fetch_option_reuse_definition?) { true }
      handler.define_singleton_method(:_fetch_option_thickness) { THICKNESS.mm }
      handler.define_singleton_method(:_fetch_option_measure_type_inside?) { false }
      handler.define_singleton_method(:_fetch_option_measure_type_outside?) { false }
      handler.define_singleton_method(:_fetch_option_measure_type_centered?) { true }
      handler.define_singleton_method(:_fetch_option_ask_name?) { false } if handler.respond_to?(:_fetch_option_ask_name?, true)
      handler.define_singleton_method(:_get_picked_material) { nil }
      yield handler
    ensure
      model.select_tool(nil)
    end
  end

  # { 'created' => …, 'reused' => [ shelf definition name or nil ] } : what
  # the caisson gained once the divider was built.
  def self.run_case(model, id)
    fixture = build(model, id)
    caisson = fixture['caisson']
    t = caisson.transformation
    with_handler(model) do |handler|
      picker = HingeFixture::Picker.new
      side = fixture['SIDE_L']
      picker.picked_face_path = [ caisson, side, side.definition.entities.grep(Sketchup::Face).find { |face| face.normal.x > 0.9 } ]
      handler.send(:_pick_part, picker, model.active_view)
      raise 'no active part' unless handler.has_active_part?
      cavities_def = handler.send(:_get_cavities_def)
      raise 'no cavities' unless cavities_def.is_a?(OCL::CavitiesDef) && cavities_def.valid?
      point = Geom::Point3d.new(POINT.map(&:mm)).transform(t)
      fragment_def = cavities_def.fragment_defs_for_point(point).find { |candidate| !candidate.overall? }
      raise 'no compartment' if fragment_def.nil?

      # The pick is short-circuited : the compartment and the normal are given
      handler.define_singleton_method(:_compute_divider_context) { |_point, _view| [ cavities_def, fragment_def, NORMAL_3F ] }

      before = caisson.definition.entities.grep(Sketchup::ComponentInstance).to_a
      raise 'divider not built' unless handler.send(:_create_entity, point, model.active_view)
      added = caisson.definition.entities.grep(Sketchup::ComponentInstance).to_a - before
      raise "#{added.length} instances added instead of 1" unless added.length == 1

      divider = added.first
      {
        'recursive' => divider.definition == caisson.definition,
        'shares_shelf' => !fixture['SHELF'].nil? && divider.definition == fixture['SHELF'].definition,
      }
    end
  ensure
    caisson.erase! if !caisson.nil? && caisson.valid?
  end

  EXPECTED = {
    'component' => { 'recursive' => false, 'shares_shelf' => true },
    'loose' => { 'recursive' => false, 'shares_shelf' => false },
  }

  # The results by case - computed, then undone.
  def self.results
    model = Sketchup.active_model
    results = {}
    HingeFixture.aborted(model) do |_dir|
      CASES.each do |id|
        begin
          results[id] = run_case(model, id)
        rescue Exception => e
          results[id] = { 'error' => "#{e.class}: #{e.message} @ #{e.backtrace.first(3).join(' < ')}" }
        end
      end
    end
    results
  end

  # Why the given result is wrong, nil when it is right.
  def self.failure(id, result)
    return result['error'] if result.key?('error')
    return "#{result.inspect} instead of #{EXPECTED[id].inspect}" unless result == EXPECTED[id]
    nil
  end

  def self.run
    results.map { |id, result|
      failure = failure(id, result)
      "#{id} #{failure.nil? ? 'PASS' : "FAIL(#{failure})"}"
    }.join("\n")
  end

end

if defined?(TestUp::TestCase)

  class TC_Ladb_Tool_SmartBuildDividerReuse < TestUp::TestCase

    def test_reuse_definition
      results = DividerReuseRegression.results
      DividerReuseRegression::CASES.each do |id|
        failure = DividerReuseRegression.failure(id, results[id])
        assert(failure.nil?, "#{id} : #{failure}\n#{results[id].inspect}")
      end
    end

  end

end
