return {
    id = 'engine_t4',
    category = 'locomotion',
    category_order = 10,
    research_required = 'drive_system_t4',
    type = 'engine',
    costs = {iron_plates = 700, iron_parts = 750, copper_parts = 600, gears = 900, ceramic = 400, glass = 240},
    points = {manual = 650, creative = 500, intellectual = 800},
    w = 15,
    h = 4,
    work = {
        salary = 16,
        shifts = {
            {0, 8},
            {8, 16},
            {16, 24},
        },
        max_employees = 2,
    },
    engine = {
        fuel = {coal = 400, dirty_water = 1800},
        fuel_alternatives = {{logs = 1000, dirty_water = 1800}},
        power = 32000,
        warming_up_time = 60,
        engine_time = 720,
    },
    tier = 3,
}
