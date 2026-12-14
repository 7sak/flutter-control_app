-- ============================================================================
-- SCHEMA COMPLETO — CONTROL APP (Flutter + Supabase)
-- Ejecutar en: Supabase Dashboard > SQL Editor > New query
-- ============================================================================

-- 1. TABLAS PRINCIPALES
CREATE TABLE IF NOT EXISTS public.profiles (
  id uuid REFERENCES auth.users ON DELETE CASCADE PRIMARY KEY,
  email text NOT NULL,
  role text NOT NULL DEFAULT 'worker' CHECK (role IN ('admin', 'worker'))
);

CREATE TABLE IF NOT EXISTS public.products (
  id uuid DEFAULT gen_random_uuid() PRIMARY KEY,
  name text NOT NULL,
  stock int NOT NULL DEFAULT 0 CHECK (stock >= 0),
  cost_price numeric NOT NULL DEFAULT 0 CHECK (cost_price >= 0),
  selling_price numeric NOT NULL DEFAULT 0 CHECK (selling_price >= 0),
  created_at timestamptz DEFAULT timezone('utc'::text, now()) NOT NULL
);

CREATE TABLE IF NOT EXISTS public.sales (
  id uuid DEFAULT gen_random_uuid() PRIMARY KEY,
  total_amount numeric NOT NULL DEFAULT 0,
  payment_method text NOT NULL,
  customer_name text,
  sold_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  created_at timestamptz DEFAULT timezone('utc'::text, now()) NOT NULL
);

CREATE TABLE IF NOT EXISTS public.sale_items (
  id uuid DEFAULT gen_random_uuid() PRIMARY KEY,
  sale_id uuid REFERENCES public.sales(id) ON DELETE CASCADE NOT NULL,
  product_id uuid REFERENCES public.products(id) ON DELETE SET NULL,
  product_name text NOT NULL,
  quantity int NOT NULL CHECK (quantity > 0),
  unit_cost numeric NOT NULL DEFAULT 0,
  unit_price numeric NOT NULL DEFAULT 0
);

CREATE TABLE IF NOT EXISTS public.expenses (
  id uuid DEFAULT gen_random_uuid() PRIMARY KEY,
  description text NOT NULL,
  amount numeric NOT NULL CHECK (amount > 0),
  category text NOT NULL,
  created_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  created_at timestamptz DEFAULT timezone('utc'::text, now()) NOT NULL
);

-- 2. TRIGGER DE PERFILES AL REGISTRAR NUEVOS USUARIOS
CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  INSERT INTO public.profiles (id, email, role)
  VALUES (new.id, new.email, 'worker')
  ON CONFLICT (id) DO NOTHING;
  RETURN new;
END;
$$;

DROP TRIGGER IF EXISTS on_auth_user_created ON auth.users;
CREATE TRIGGER on_auth_user_created
  AFTER INSERT ON auth.users
  FOR EACH ROW EXECUTE PROCEDURE public.handle_new_user();

-- 3. SECUENCIA DE CLIENTES AUTOMÁTICOS (Cliente 1, Cliente 2...)
CREATE SEQUENCE IF NOT EXISTS public.guest_customer_seq START 1;

-- 4. FUNCIÓN RPC ATÓMICA PARA PROCESAR VENTAS Y DESCONTAR INVENTARIO
CREATE OR REPLACE FUNCTION public.process_sale(
  p_payment_method text,
  p_items jsonb,
  p_customer_name text DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_sale_id uuid;
  v_item jsonb;
  v_product record;
  v_qty int;
  v_total numeric := 0;
  v_final_customer text;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Usuario no autenticado';
  END IF;

  IF p_items IS NULL OR jsonb_array_length(p_items) = 0 THEN
    RAISE EXCEPTION 'El carrito de venta está vacío';
  END IF;

  IF p_customer_name IS NULL OR TRIM(p_customer_name) = '' THEN
    v_final_customer := 'Cliente ' || nextval('guest_customer_seq');
  ELSE
    v_final_customer := TRIM(p_customer_name);
  END IF;

  INSERT INTO public.sales (total_amount, payment_method, customer_name, sold_by)
  VALUES (0, p_payment_method, v_final_customer, auth.uid())
  RETURNING id INTO v_sale_id;

  FOR v_item IN SELECT * FROM jsonb_array_elements(p_items)
  LOOP
    v_qty := (v_item->>'quantity')::int;

    SELECT id, name, stock, cost_price, selling_price
    INTO v_product
    FROM public.products
    WHERE id = (v_item->>'product_id')::uuid
    FOR UPDATE;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'Producto no encontrado en inventario';
    END IF;

    IF v_product.stock < v_qty THEN
      RAISE EXCEPTION 'Stock insuficiente para % (disponible: %)', v_product.name, v_product.stock;
    END IF;

    INSERT INTO public.sale_items (
      sale_id, product_id, product_name, quantity, unit_cost, unit_price
    )
    VALUES (
      v_sale_id,
      v_product.id,
      v_product.name,
      v_qty,
      v_product.cost_price,
      v_product.selling_price
    );

    UPDATE public.products
    SET stock = stock - v_qty
    WHERE id = v_product.id;

    v_total := v_total + (v_product.selling_price * v_qty);
  END LOOP;

  UPDATE public.sales
  SET total_amount = v_total
  WHERE id = v_sale_id;

  RETURN v_sale_id;
END;
$$;

-- 5. PERMISOS BASE DE ESQUEMA Y EJECUCIÓN
GRANT USAGE ON SCHEMA public TO anon, authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public TO authenticated;
GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO authenticated;
GRANT EXECUTE ON FUNCTION public.process_sale(text, jsonb, text) TO authenticated;

-- 6. ROW LEVEL SECURITY (RLS) Y POLÍTICAS DE ACCESO
ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.products ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.sales ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.sale_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.expenses ENABLE ROW LEVEL SECURITY;

-- Profiles
DROP POLICY IF EXISTS "profiles_select_authenticated" ON public.profiles;
CREATE POLICY "profiles_select_authenticated"
ON public.profiles FOR SELECT TO authenticated USING (true);

-- Products
DROP POLICY IF EXISTS "products_select_authenticated" ON public.products;
CREATE POLICY "products_select_authenticated"
ON public.products FOR SELECT TO authenticated USING (true);

DROP POLICY IF EXISTS "products_insert_authenticated" ON public.products;
CREATE POLICY "products_insert_authenticated"
ON public.products FOR INSERT TO authenticated WITH CHECK (true);

DROP POLICY IF EXISTS "products_update_authenticated" ON public.products;
CREATE POLICY "products_update_authenticated"
ON public.products FOR UPDATE TO authenticated USING (true) WITH CHECK (true);

-- Sales
DROP POLICY IF EXISTS "sales_select_authenticated" ON public.sales;
CREATE POLICY "sales_select_authenticated"
ON public.sales FOR SELECT TO authenticated USING (true);

DROP POLICY IF EXISTS "sales_insert_authenticated" ON public.sales;
CREATE POLICY "sales_insert_authenticated"
ON public.sales FOR INSERT TO authenticated WITH CHECK (true);

-- Sale Items
DROP POLICY IF EXISTS "sale_items_select_authenticated" ON public.sale_items;
CREATE POLICY "sale_items_select_authenticated"
ON public.sale_items FOR SELECT TO authenticated USING (true);

DROP POLICY IF EXISTS "sale_items_insert_authenticated" ON public.sale_items;
CREATE POLICY "sale_items_insert_authenticated"
ON public.sale_items FOR INSERT TO authenticated WITH CHECK (true);

-- Expenses (Lectura e inserción restringida a rol 'admin')
DROP POLICY IF EXISTS "expenses_select_admin" ON public.expenses;
CREATE POLICY "expenses_select_admin"
ON public.expenses FOR SELECT TO authenticated
USING (
  EXISTS (
    SELECT 1 FROM public.profiles
    WHERE profiles.id = auth.uid() AND profiles.role = 'admin'
  )
);

DROP POLICY IF EXISTS "expenses_insert_admin" ON public.expenses;
CREATE POLICY "expenses_insert_admin"
ON public.expenses FOR INSERT TO authenticated
WITH CHECK (
  EXISTS (
    SELECT 1 FROM public.profiles
    WHERE profiles.id = auth.uid() AND profiles.role = 'admin'
  )
);