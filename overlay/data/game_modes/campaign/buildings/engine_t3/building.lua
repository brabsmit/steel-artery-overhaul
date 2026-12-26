return {
    id = 'engine_t3',
    category = 'locomotion',
    category_order = 8,
    research_required = 'drive_system_t3',
    type = 'engine',
    costs = {iron_plates = 450, iron_parts = 480, copper_parts = 320, gears = 600, ceramic = 280, fabrics = 140},
    points = {manual = 520, creative = 400, intellectual = 650},
    w = 15,
    h = 4,
    work = {
        salary = 14,
        shifts = {
            {0, 8},
            {8, 16},
            {16, 24},
        },
        max_employees = 2,
    },
    engine = {
        fuel = {coal = 320, dirty_water = 1500},
        fuel_alternatives = {{logs = 800, dirty_water = 1500}},
        power = 16000,
        warming_up_time = 90,
        engine_time = 480,
    },
    tier = 3,
}
