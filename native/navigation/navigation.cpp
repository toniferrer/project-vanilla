#include <godot_cpp/classes/geometry2d.hpp>
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/math.hpp>
#include <godot_cpp/godot.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/dictionary.hpp>

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <unordered_map>
#include <vector>

namespace godot {
namespace {

Vector2i cell_of(Vector2 point, real_t size) {
	return Vector2i((point / size).floor());
}

uint64_t cell_key(Vector2i cell) {
	return (uint64_t(uint32_t(cell.x)) << 32) | uint32_t(cell.y);
}

bool intersects_area(Vector2 start, Vector2 end, Rect2 area) {
	const Vector2 direction = end - start;
	const Vector2 area_end = area.get_end();
	double enter = 0.0;
	double leave = 1.0;
	for (int axis = 0; axis < 2; ++axis) {
		if (direction[axis] == 0.0) {
			if (start[axis] < area.position[axis] || start[axis] > area_end[axis]) {
				return false;
			}
			continue;
		}
		const double first = (double(area.position[axis]) - start[axis]) / direction[axis];
		const double second = (double(area_end[axis]) - start[axis]) / direction[axis];
		enter = std::max(enter, std::min(first, second));
		leave = std::min(leave, std::max(first, second));
		if (enter > leave) {
			return false;
		}
	}
	return true;
}

} // namespace

class DistopiaNavigation : public RefCounted {
	GDCLASS(DistopiaNavigation, RefCounted)

	struct Pedestrian {
		Vector2 position;
		double priority;
	};

	struct Block {
		Vector2 start;
		Vector2 end;
		double spacing;
		int64_t blocker;
		Vector2 center;
	};

	double spacing = 1.0;
	std::unordered_map<uint64_t, std::vector<int64_t>> cells;
	std::unordered_map<int64_t, Pedestrian> pedestrians;
	std::unordered_map<int64_t, Block> blocks;
	std::vector<Rect2> checked_obstacles;

	bool has_priority(int64_t id, int64_t other, double override_priority) const {
		const auto resident = pedestrians.find(id);
		const double priority = std::isfinite(override_priority) ? override_priority :
				(resident == pedestrians.end() ? 0.0 : resident->second.priority);
		const double other_priority = pedestrians.at(other).priority;
		return Math::is_equal_approx(priority, other_priority) ? id < other : priority > other_priority;
	}

protected:
	static void _bind_methods() {
		ClassDB::bind_method(D_METHOD("set_spacing", "value"), &DistopiaNavigation::set_spacing);
		ClassDB::bind_method(D_METHOD("update_pedestrian", "id", "point", "priority"), &DistopiaNavigation::update_pedestrian);
		ClassDB::bind_method(D_METHOD("set_pedestrian_priority", "id", "priority"), &DistopiaNavigation::set_pedestrian_priority);
		ClassDB::bind_method(D_METHOD("pedestrian_crowding", "point", "radius"), &DistopiaNavigation::pedestrian_crowding);
		ClassDB::bind_method(D_METHOD("step_is_clear", "id", "start", "end", "factor", "fair", "priority", "detail_area"),
				&DistopiaNavigation::step_is_clear);
		ClassDB::bind_method(D_METHOD("segment_is_clear", "start", "end", "obstacles", "obstacles_by_cell", "cell_size", "tolerance"),
				&DistopiaNavigation::segment_is_clear);
	}

public:
	void set_spacing(double value) {
		spacing = value;
	}

	void update_pedestrian(int64_t id, Vector2 point, double priority) {
		const bool finite = point.is_finite();
		const auto resident = pedestrians.find(id);
		if (!finite) {
			blocks.erase(id);
		}
		const Vector2i cell = finite ? cell_of(point, spacing) : Vector2i();
		if (resident != pedestrians.end()) {
			const Vector2i old_cell = cell_of(resident->second.position, spacing);
			if (finite && cell == old_cell) {
				resident->second = { point, priority };
				return;
			}
			const auto bucket = cells.find(cell_key(old_cell));
			auto &occupants = bucket->second;
			occupants.erase(std::find(occupants.begin(), occupants.end(), id));
			if (occupants.empty()) {
				cells.erase(bucket);
			}
			if (!finite) {
				pedestrians.erase(resident);
				return;
			}
		}
		if (finite) {
			// Conserva el orden de inserción de cada celda para elegir el mismo bloqueante.
			cells[cell_key(cell)].push_back(id);
			pedestrians.insert_or_assign(id, Pedestrian{ point, priority });
		}
	}

	void set_pedestrian_priority(int64_t id, double priority) {
		const auto resident = pedestrians.find(id);
		if (resident != pedestrians.end()) {
			resident->second.priority = priority;
		}
	}

	int64_t pedestrian_crowding(Vector2 point, double radius) const {
		radius = radius < 0.0 ? spacing : radius;
		const double squared = radius * radius;
		const Vector2 margin(radius, radius);
		const Vector2i first = cell_of(point - margin, spacing);
		const Vector2i last = cell_of(point + margin, spacing);
		int64_t count = 0;
		for (int y = first.y; y <= last.y; ++y) {
			for (int x = first.x; x <= last.x; ++x) {
				const auto bucket = cells.find(cell_key(Vector2i(x, y)));
				if (bucket == cells.end()) {
					continue;
				}
				for (const int64_t id : bucket->second) {
					count += point.distance_squared_to(pedestrians.at(id).position) < squared;
				}
			}
		}
		return count;
	}

	bool step_is_clear(int64_t id, Vector2 start, Vector2 end, double factor, bool fair,
			double priority_override, Rect2 detail_area) {
		if (cells.empty()) {
			return true;
		}
		const Vector2 lower = start.min(end);
		const Vector2 upper = start.max(end);
		if (detail_area.has_area()) {
			const Vector2 limit = detail_area.get_end();
			if (upper.x < detail_area.position.x || lower.x > limit.x ||
					upper.y < detail_area.position.y || lower.y > limit.y) {
				return true;
			}
		}
		const double step_spacing = spacing * factor;
		const auto block = blocks.find(id);
		if (block != blocks.end() && block->second.start == start && block->second.end == end &&
				block->second.spacing == step_spacing) {
			const auto blocker = pedestrians.find(block->second.blocker);
			if (blocker != pedestrians.end() && blocker->second.position == block->second.center) {
				if (!fair || !has_priority(id, blocker->first, priority_override)) {
					return false;
				}
				blocks.erase(block);
			}
		}
		const Vector2 margin(step_spacing, step_spacing);
		const Vector2i first = cell_of(lower - margin, spacing);
		const Vector2i last = cell_of(upper + margin, spacing);
		const double spacing_squared = step_spacing * step_spacing;
		const double priority_squared = spacing_squared * 0.5 * 0.5;
		const Vector2 step = end - start;
		const bool stationary = start == end;
		for (int y = first.y; y <= last.y; ++y) {
			for (int x = first.x; x <= last.x; ++x) {
				const auto bucket = cells.find(cell_key(Vector2i(x, y)));
				if (bucket == cells.end()) {
					continue;
				}
				for (const int64_t other : bucket->second) {
					if (other == id) {
						continue;
					}
					const Vector2 center = pedestrians.at(other).position;
					const Vector2 outside = (lower - center).max(center - upper).max(Vector2());
					if (outside.length_squared() >= spacing_squared) {
						continue;
					}
					if (!stationary && start.distance_squared_to(center) < spacing_squared &&
							step.dot(start - center) >= 0.0) {
						continue;
					}
					const Vector2 nearest = stationary ? start :
							Geometry2D::get_singleton()->get_closest_point_to_segment(center, start, end);
					const double distance_squared = nearest.distance_squared_to(center);
					if (distance_squared < spacing_squared) {
						if (fair && distance_squared >= priority_squared && has_priority(id, other, priority_override)) {
							continue;
						}
						blocks.insert_or_assign(id, Block{ start, end, step_spacing, other, center });
						return false;
					}
				}
			}
		}
		return true;
	}

	bool segment_is_clear(Vector2 start, Vector2 end, const Array &obstacles,
			const Dictionary &obstacles_by_cell, double cell_size, double tolerance) {
		const Vector2 lower = start.min(end);
		const Vector2 upper = start.max(end);
		const Vector2i first = cell_of(lower, cell_size);
		const Vector2i last = cell_of(upper, cell_size);
		if (first == last || 1 + last.x - first.x + 2 * (last.y - first.y) >= obstacles.size()) {
			const Variant bucket = first == last ? obstacles_by_cell.get(first, Variant()) : Variant(obstacles);
			if (bucket.get_type() == Variant::NIL) {
				return true;
			}
			for (const Variant &entry : Array(bucket)) {
				if (intersects_area(start, end, Rect2(entry).grow(-tolerance))) {
					return false;
				}
			}
			return true;
		}

		checked_obstacles.clear();
		const Vector2 top = start.y <= end.y ? start : end;
		const Vector2 bottom = start.y <= end.y ? end : start;
		const double slope = top.y == bottom.y ? 0.0 :
				(double(bottom.x) - top.x) / (double(bottom.y) - top.y);
		double row_start = top.x;
		for (int y = first.y; y <= last.y; ++y) {
			const double row_end = y == last.y ? bottom.x :
					std::clamp(top.x + ((y + 1) * cell_size - top.y) * slope, double(lower.x), double(upper.x));
			const int left = int(std::floor(std::min(row_start, row_end) / cell_size));
			const int right = int(std::floor(std::max(row_start, row_end) / cell_size));
			row_start = row_end;
			for (int x = left; x <= right; ++x) {
				const Variant bucket = obstacles_by_cell.get(Vector2i(x, y), Variant());
				if (bucket.get_type() == Variant::NIL) {
					continue;
				}
				for (const Variant &entry : Array(bucket)) {
					const Rect2 obstacle = entry;
					if (std::find(checked_obstacles.begin(), checked_obstacles.end(), obstacle) != checked_obstacles.end()) {
						continue;
					}
					checked_obstacles.push_back(obstacle);
					if (intersects_area(start, end, obstacle.grow(-tolerance))) {
						return false;
					}
				}
			}
		}
		return true;
	}
};

void initialize_navigation(ModuleInitializationLevel level) {
	if (level == MODULE_INITIALIZATION_LEVEL_SCENE) {
		ClassDB::register_class<DistopiaNavigation>();
	}
}

void uninitialize_navigation(ModuleInitializationLevel) {}

} // namespace godot

extern "C" GDExtensionBool GDE_EXPORT distopia_navigation_init(
		GDExtensionInterfaceGetProcAddress get_proc_address, GDExtensionClassLibraryPtr library,
		GDExtensionInitialization *initialization) {
	godot::GDExtensionBinding::InitObject init(get_proc_address, library, initialization);
	init.register_initializer(godot::initialize_navigation);
	init.register_terminator(godot::uninitialize_navigation);
	init.set_minimum_library_initialization_level(godot::MODULE_INITIALIZATION_LEVEL_SCENE);
	return init.init();
}
