-- 0002_seed.sql: Realistic Egyptian Restaurant Seed Data (Golden Grill - جولدن جريل)
-- Two Cairo branches: Nasr City (Abbas El Akkad) and Heliopolis (El Korba)

INSERT OR IGNORE INTO branches (
  id, name_ar, name_en, address_ar, lat, lng, delivery_radius_km, zones_json,
  is_open, max_active_orders, prep_base_minutes, delivery_fee_piasters, printer_ip, printer_port, created_at
) VALUES
(
  'br_nasr',
  'جولدن جريل — فرع مدينة نصر',
  'Golden Grill — Nasr City',
  '42 شارع عباس العقاد، المنطقة الأولى، مدينة نصر، القاهرة',
  30.0626, 31.3357, 9.0,
  '["مدينة نصر","عباس العقاد","مكرم عبيد","الحي السابع","الحي الثامن","زهراء مدينة نصر","التجمع الأول","رابعة العدوية"]',
  1, 25, 14, 2500, '192.168.1.200', 9100, 1766700000000
),
(
  'br_helio',
  'جولدن جريل — فرع مصر الجديدة',
  'Golden Grill — Heliopolis',
  '18 شارع بغداد، الكوربة، مصر الجديدة، القاهرة',
  30.0911, 31.3282, 9.0,
  '["مصر الجديدة","الكوربة","روكسي","الميرغني","النزهة","شيراتون","ميدان الحجاز","أرض الجولف"]',
  1, 25, 15, 2500, '192.168.2.200', 9100, 1766700000000
);

INSERT OR IGNORE INTO categories (id, name_ar, name_en, icon_key, tint_hex, sort_order) VALUES
('burger', 'برجر مشوي', 'Flame Burgers', 'burger', '#D97706', 1),
('chicken', 'فراخ كريسبي', 'Crispy Chicken', 'chicken', '#EA580C', 2),
('grill', 'مشويات وستيك', 'Grill & Steak', 'grill', '#78350F', 3),
('sides', 'مقبلات وبطاطس', 'Sides & Fries', 'sides', '#4F8C12', 4),
('dessert', 'حلويات', 'Desserts', 'dessert', '#9D174D', 5),
('drinks', 'مشروبات', 'Drinks', 'drinks', '#0284C7', 6);

INSERT OR IGNORE INTO menu_items (
  id, category_id, name_ar, name_en, description_ar, description_en,
  base_price_piasters, calories, prep_minutes, rating, reviews_label, image_url,
  for_you, branch_only_id, options_json, is_active
) VALUES
(
  'double-classic', 'burger',
  'دبل كلاسيك برجر مشوي على اللهب', 'Double Classic Flame Burger',
  'قطعتين لحم بقري بلدي صافي مشوي على اللهب مع جبنة شيدر سايحة وخس ومخلل وصوص جولدن السري في عيش بريوش بالسمسم.',
  'Two flame-seared beef patties, melted cheddar, crisp lettuce, pickles, and signature Golden sauce in a sesame brioche bun.',
  16500, 580, 12, 4.8, '2.1k',
  'https://images.unsplash.com/photo-1568901346375-23c9450c58cd?w=600&q=80',
  1, NULL,
  '[{"id":"size","titleAr":"الحجم","titleEn":"Size","isRadio":true,"isRequired":true,"badgeAr":"اختر 1","choices":[{"id":"regular","nameAr":"ساندوتش عادي","deltaPiasters":0},{"id":"large","nameAr":"لارج ثلاثي اللحم","deltaPiasters":4500},{"id":"combo","nameAr":"كومبو (بطاطس + مشروب)","deltaPiasters":7500}]},{"id":"addons","titleAr":"إضافات خاصة","titleEn":"Add-ons","isRadio":false,"isRequired":false,"badgeAr":"اختياري","choices":[{"id":"extra-cheddar","nameAr":"شريحة جبنة شيدر إضافية","deltaPiasters":2500},{"id":"beef-bacon","nameAr":"بيف بيكون مدخن","deltaPiasters":3500},{"id":"jalapeno","nameAr":"هالبينو حار","deltaPiasters":1000}]},{"id":"sauces","titleAr":"الصوصات","titleEn":"Sauces","isRadio":false,"isRequired":false,"badgeAr":"اختياري","choices":[{"id":"bbq","nameAr":"صوص باربكيو مدخن","deltaPiasters":1500},{"id":"garlic-mayo","nameAr":"تومية مايو بالثوم","deltaPiasters":1500},{"id":"spicy-fire","nameAr":"صوص فاير الحار","deltaPiasters":1500}]}]',
  1
),
(
  'mushroom-swiss', 'burger',
  'مشروم سويس برجر بالجبنة السويسرية', 'Mushroom Swiss Burger',
  'قطعة بيف مشوية مع مشروم فريش متشوح بالزبدة وجبنة سويسرية سايحة وصوص البصل المكرمل.',
  'Chargrilled beef patty topped with butter-sauteed mushrooms, melted Swiss cheese, and caramelized onion glaze.',
  18500, 610, 14, 4.9, '1.4k',
  'https://images.unsplash.com/photo-1550547660-d9450f859349?w=600&q=80',
  1, NULL,
  '[{"id":"size","titleAr":"الحجم","titleEn":"Size","isRadio":true,"isRequired":true,"badgeAr":"اختر 1","choices":[{"id":"regular","nameAr":"ساندوتش عادي","deltaPiasters":0},{"id":"combo","nameAr":"كومبو (بطاطس + مشروب)","deltaPiasters":7500}]},{"id":"addons","titleAr":"إضافات خاصة","titleEn":"Add-ons","isRadio":false,"isRequired":false,"badgeAr":"اختياري","choices":[{"id":"extra-mushroom","nameAr":"مشروم إضافي","deltaPiasters":2500},{"id":"extra-cheddar","nameAr":"جبنة إضافية","deltaPiasters":2500}]}]',
  1
),
(
  'crispy-chicken', 'chicken',
  'كريسبي تشيكن فيليه مقرمش', 'Crispy Chicken Fillet',
  'صدر دجاج متبل بخلطة الأعشاب الذهبية ومقلي لقرمشة مثالية مع خس ومايونيز كريمي في عيش محمص.',
  'Golden herb-breaded chicken breast fillet with shredded lettuce and creamy mayo in a toasted bun.',
  14000, 440, 11, 4.7, '1.7k',
  'https://images.unsplash.com/photo-1615557960916-5f4791effe9d?w=600&q=80',
  1, NULL,
  '[{"id":"size","titleAr":"الحجم","titleEn":"Size","isRadio":true,"isRequired":true,"badgeAr":"اختر 1","choices":[{"id":"regular","nameAr":"ساندوتش عادي","deltaPiasters":0},{"id":"combo","nameAr":"كومبو (بطاطس + كول سلو + مشروب)","deltaPiasters":8000}]},{"id":"addons","titleAr":"إضافات","titleEn":"Add-ons","isRadio":false,"isRequired":false,"badgeAr":"اختياري","choices":[{"id":"extra-cheddar","nameAr":"جبنة شيدر","deltaPiasters":2500},{"id":"turkey-slice","nameAr":"تركي مدخن","deltaPiasters":3000}]}]',
  1
),
(
  'spicy-broast-box', 'chicken',
  'بوكس بروستد فراخ مقرمشة حارة (4 قطع)', 'Spicy Broasted Chicken Box (4 pcs)',
  '4 قطع دجاج بروستد مقرمش حار بتتبيلة جولدن جريل، يقدم مع بطاطس وكول سلو وعيش كيزر وتومية.',
  '4 pieces of crunchy spicy broasted chicken served with fries, coleslaw, bun, and garlic dip.',
  21500, 790, 16, 4.8, '980',
  'https://images.unsplash.com/photo-1626082927389-6cd097cdc6ec?w=600&q=80',
  1, NULL,
  '[{"id":"spice","titleAr":"درجة الحرارة","titleEn":"Spice Level","isRadio":true,"isRequired":true,"badgeAr":"اختر 1","choices":[{"id":"spicy","nameAr":"سبايسي حار","deltaPiasters":0},{"id":"original","nameAr":"عادي بدون شطة","deltaPiasters":0}]}]',
  1
),
(
  'ribeye-steak', 'grill',
  'ستيك ريب آي مشوي على الفحم', 'Chargrilled Prime Ribeye Steak',
  'قطعة ريب آي بقري فاخرة 320 جرام مشوية على الفحم مع زبدة الثوم والأعشاب وخضار سوتيه وبطاطس ويدجز.',
  '320g chargrilled prime ribeye finished with garlic herb butter, sauteed vegetables, and potato wedges.',
  46500, 680, 22, 4.9, '640',
  'https://images.unsplash.com/photo-1544025162-d76694265947?w=600&q=80',
  0, NULL,
  '[{"id":"doneness","titleAr":"درجة التسوية","titleEn":"Doneness","isRadio":true,"isRequired":true,"badgeAr":"اختر 1","choices":[{"id":"medium","nameAr":"ميديم (متوسط)","deltaPiasters":0},{"id":"medium-well","nameAr":"ميديم ويل","deltaPiasters":0},{"id":"well-done","nameAr":"ويل دان (تسوية كاملة)","deltaPiasters":0}]}]',
  1
),
(
  'mixed-kofta-grill', 'grill',
  'وجبة مشويات مشكل كفتة وشيش طاووق', 'Mixed Kofta & Shish Tawook Platter',
  'أسياخ كفتة بلدي وشيش طاووق مشوية على الفحم مع أرز بسمتي مبهر وسلطة طحينة وعيش بلدي ساخن.',
  'Charcoal-grilled beef kofta and shish tawook skewers with spiced basmati rice, tahini, and fresh baladi bread.',
  24500, 720, 18, 4.8, '1.1k',
  'https://images.unsplash.com/photo-1555939594-58d7cb561ad1?w=600&q=80',
  1, NULL,
  '[]',
  1
),
(
  'fries-box', 'sides',
  'بطاطس مقلية ذهبية بملح الأعشاب', 'Golden Herb French Fries',
  'بطاطس مقلية ذهبية مقرمشة من الخارج وهشة من الداخل متبلة بملح البحر والأعشاب.',
  'Crispy golden fries seasoned with sea salt and aromatic herbs.',
  5500, 340, 8, 4.6, '1.3k',
  'https://images.unsplash.com/photo-1573080496219-bb080dd4f877?w=600&q=80',
  0, NULL,
  '[{"id":"addons","titleAr":"إضافات البطاطس","titleEn":"Toppings","isRadio":false,"isRequired":false,"badgeAr":"اختياري","choices":[{"id":"cheese-sauce","nameAr":"صوص جبنة شيدر سايحة","deltaPiasters":2500},{"id":"jalapeno","nameAr":"قطع هالبينو","deltaPiasters":1000}]}]',
  1
),
(
  'coleslaw-cup', 'sides',
  'سلطة كول سلو كريمي طازجة', 'Creamy Fresh Coleslaw',
  'كرنب طازج وجزر مبشور بصوص الكول سلو الكريمي الخاص المحضر يوميًا.',
  'Freshly shredded cabbage and carrots in house-made creamy dressing.',
  4000, 190, 4, 4.7, '860',
  'https://images.unsplash.com/photo-1625944525533-473f1a3d54e7?w=600&q=80',
  0, NULL,
  '[]',
  1
),
(
  'choco-donut', 'dessert',
  'دونات شوكولاتة بلجيكي غنية', 'Belgian Chocolate Glaze Donut',
  'دونات بريوش هشة مغطاة بطبقة شوكولاتة بلجيكية داكنة ورقائق البندق المحمص.',
  'Fluffy brioche donut dipped in rich Belgian dark chocolate glaze and roasted hazelnut flakes.',
  7500, 290, 5, 4.8, '810',
  'https://images.unsplash.com/photo-1551024601-bec78aea704b?w=600&q=80',
  0, NULL,
  '[]',
  1
),
(
  'fresh-lemon-mint', 'drinks',
  'ليمون بالنعناع الفريش المثلج', 'Iced Fresh Lemon Mint',
  'عصير ليمون طبيعي مضروب مع أوراق النعناع الطازجة والثلج المجروش.',
  'Freshly squeezed lemon blended with garden mint leaves and crushed ice.',
  4500, 120, 4, 4.9, '1.5k',
  'https://images.unsplash.com/photo-1513558161293-cdaf765ed2fd?w=600&q=80',
  0, NULL,
  '[]',
  1
),
(
  'nasr-family-feast', 'grill',
  'وليمة عباس العقاد العائلية (خاص بفرع مدينة نصر)', 'Abbas El Akkad Family Feast',
  'عرض خاص بفرع مدينة نصر: 4 ساندوتشات برجر مشوي + 4 قطع بروستد + باكت بطاطس عائلي + لتر مشروب.',
  'Nasr City exclusive: 4 flame burgers, 4 broasted chicken pieces, family fries, and beverages.',
  59000, 2400, 22, 4.9, '420',
  'https://images.unsplash.com/photo-1561758033-d89a9ad46330?w=600&q=80',
  1, 'br_nasr',
  '[]',
  1
),
(
  'korba-smoked-brisket', 'burger',
  'ساندوتش بريسكت الكوربة المدخن (خاص بفرع مصر الجديدة)', 'El Korba Smoked Brisket Burger',
  'عرض خاص بفرع مصر الجديدة: شرائح بريسكت مدخنة 8 ساعات مع صوص العسل والباربكيو وجبنة مدخنة.',
  'Heliopolis exclusive: 8-hour slow-smoked beef brisket with honey BBQ glaze and smoked provolone.',
  23500, 670, 15, 4.9, '510',
  'https://images.unsplash.com/photo-1586190848861-99aa4a171e90?w=600&q=80',
  1, 'br_helio',
  '[]',
  1
);

INSERT OR IGNORE INTO vouchers (
  code, badge_ar, title_ar, subtitle_ar, discount_type, discount_value, min_subtotal_piasters, max_discount_piasters, is_active
) VALUES
('SAVE15', '15%', 'خصم 15% على الطلب', 'حد أدنى للطلب 300 جنيه', 'percent', 15, 30000, 15000, 1),
('FREE30', 'مجاني', 'توصيل مجاني بالكامل', 'حد أدنى للطلب 250 جنيه', 'free_delivery', 100, 25000, 10000, 1),
('FOODIE30', '30%', 'خصم 30% للطلبات الكبيرة', 'للطلبات فوق 600 جنيه (حد أقصى 250 جنيه)', 'percent', 30, 60000, 25000, 1);
