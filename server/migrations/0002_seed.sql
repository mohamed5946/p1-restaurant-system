-- 0002_seed.sql: Qadora (قدورة) Base Categories only
-- Note: Zero fake branches, menu items, grill/burger placeholders, or promo vouchers.
-- Real branches, products/prices/photos, and any offers are entered only after owner approval.

INSERT OR IGNORE INTO categories (id, name_ar, name_en, icon_key, tint_hex, sort_order) VALUES
('koshary', 'كشري', 'Koshary', 'koshary', '#5E2299', 1),
('tagine', 'طواجن', 'Tagines', 'tagine', '#EA9508', 2),
('crepe', 'كريبات', 'Crepes', 'crepe', '#FAAE09', 3),
('pizza', 'بيتزا', 'Pizza', 'pizza', '#342F50', 4);

