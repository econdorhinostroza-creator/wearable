-- Programa escalar_alertas() cada minuto con pg_cron. Sin esto nunca sale el aviso al segundo contacto.
-- Con el escalado a los 2 minutos y una revision por minuto, el aviso sale entre los minutos 2 y 3.
create extension if not exists pg_cron;

-- cron.schedule con el mismo nombre reemplaza el trabajo anterior: se puede repetir sin duplicar
select cron.schedule('escalar-alertas', '* * * * *', $$select public.escalar_alertas()$$);
