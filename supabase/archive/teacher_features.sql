-- Teachers, classes, lectures, registers, tests and teacher invoices: the structure as it was on 1 January 2027, before migration 019 removed it.
-- All nine tables were empty. This file is a reference for building these features again. It is NOT a migration: nothing runs it.
-- Part 1: the tables with their keys, indexes, rules and grants. Part 2: functions only these features used.
-- Part 3: how ten shared functions looked while they still knew about teachers. Part 4: columns, rules and the plan row on other tables.

set check_function_bodies = off;

-- ===== Part 1: tables =====
-- the rules below need this one first
CREATE OR REPLACE FUNCTION public.is_teacher()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select coalesce(public.my_role() = 'teacher', false)
$function$
;

-- PostgreSQL database dump
-- Dumped from database version 16.16 (Ubuntu 16.16-0ubuntu0.24.04.1)
-- Dumped by pg_dump version 16.16 (Ubuntu 16.16-0ubuntu0.24.04.1)
-- Name: attendance; Type: TABLE; Schema: public; Owner: -
CREATE TABLE public.attendance (
    teacher_id uuid NOT NULL,
    student_id uuid NOT NULL,
    on_date date NOT NULL,
    status text NOT NULL,
    source text DEFAULT 'teacher'::text NOT NULL,
    CONSTRAINT attendance_source_check CHECK ((source = ANY (ARRAY['teacher'::text, 'live'::text]))),
    CONSTRAINT attendance_status_check CHECK ((status = ANY (ARRAY['present'::text, 'late'::text, 'absent'::text])))
);
-- Name: class_members; Type: TABLE; Schema: public; Owner: -
CREATE TABLE public.class_members (
    teacher_id uuid NOT NULL,
    student_id uuid NOT NULL,
    status text DEFAULT 'active'::text NOT NULL,
    joined_at timestamp with time zone DEFAULT now() NOT NULL,
    removed_at timestamp with time zone,
    CONSTRAINT class_members_status_check CHECK ((status = ANY (ARRAY['active'::text, 'removed'::text])))
);
-- Name: invoices; Type: TABLE; Schema: public; Owner: -
CREATE TABLE public.invoices (
    id bigint NOT NULL,
    teacher_id uuid NOT NULL,
    month date NOT NULL,
    students integer NOT NULL,
    rate integer NOT NULL,
    amount_pkr integer NOT NULL,
    status text DEFAULT 'unpaid'::text NOT NULL,
    payment_id bigint,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    kind text DEFAULT 'monthly'::text NOT NULL,
    CONSTRAINT invoices_kind_check CHECK ((kind = ANY (ARRAY['monthly'::text, 'setup'::text]))),
    CONSTRAINT invoices_status_check CHECK ((status = ANY (ARRAY['unpaid'::text, 'paid'::text, 'waived'::text])))
);
-- Name: invoices_id_seq; Type: SEQUENCE; Schema: public; Owner: -
CREATE SEQUENCE public.invoices_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;
-- Name: invoices_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
ALTER SEQUENCE public.invoices_id_seq OWNED BY public.invoices.id;
-- Name: lecture_progress; Type: TABLE; Schema: public; Owner: -
CREATE TABLE public.lecture_progress (
    student_id uuid NOT NULL,
    lecture_id bigint NOT NULL,
    position_s integer DEFAULT 0 NOT NULL,
    watched_s integer DEFAULT 0 NOT NULL,
    length_s integer DEFAULT 0 NOT NULL,
    done_at timestamp with time zone,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT lecture_progress_length_s_check CHECK ((length_s >= 0)),
    CONSTRAINT lecture_progress_position_s_check CHECK ((position_s >= 0)),
    CONSTRAINT lecture_progress_watched_s_check CHECK ((watched_s >= 0))
);
-- Name: lectures; Type: TABLE; Schema: public; Owner: -
CREATE TABLE public.lectures (
    id bigint NOT NULL,
    teacher_id uuid,
    subject_id integer NOT NULL,
    title text NOT NULL,
    topic text,
    youtube_id text NOT NULL,
    duration_min integer,
    audience text DEFAULT 'subscribers'::text NOT NULL,
    published boolean DEFAULT true NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT lectures_audience_check CHECK ((audience = ANY (ARRAY['subscribers'::text, 'class'::text]))),
    CONSTRAINT lectures_youtube_id_check CHECK ((youtube_id ~ '^[A-Za-z0-9_-]{11}$'::text))
);
-- Name: lectures_id_seq; Type: SEQUENCE; Schema: public; Owner: -
CREATE SEQUENCE public.lectures_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;
-- Name: lectures_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
ALTER SEQUENCE public.lectures_id_seq OWNED BY public.lectures.id;
-- Name: live_classes; Type: TABLE; Schema: public; Owner: -
CREATE TABLE public.live_classes (
    id bigint NOT NULL,
    teacher_id uuid DEFAULT auth.uid() NOT NULL,
    title text NOT NULL,
    starts_at timestamp with time zone NOT NULL,
    duration_min integer DEFAULT 60 NOT NULL,
    link text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT live_classes_duration_min_check CHECK (((duration_min >= 10) AND (duration_min <= 300))),
    CONSTRAINT live_classes_link_check CHECK (((link ~* '^https://[^\s<>"]+$'::text) AND ((char_length(link) >= 12) AND (char_length(link) <= 400)))),
    CONSTRAINT live_classes_title_check CHECK (((char_length(title) >= 1) AND (char_length(title) <= 140)))
);
-- Name: live_classes_id_seq; Type: SEQUENCE; Schema: public; Owner: -
CREATE SEQUENCE public.live_classes_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;
-- Name: live_classes_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
ALTER SEQUENCE public.live_classes_id_seq OWNED BY public.live_classes.id;
-- Name: teacher_applications; Type: TABLE; Schema: public; Owner: -
CREATE TABLE public.teacher_applications (
    id bigint NOT NULL,
    full_name text NOT NULL,
    email text NOT NULL,
    phone text NOT NULL,
    city text,
    country text DEFAULT 'Pakistan'::text,
    subjects text[] DEFAULT '{}'::text[] NOT NULL,
    levels text[] DEFAULT '{}'::text[] NOT NULL,
    experience text,
    students text,
    links text,
    note text,
    status text DEFAULT 'pending'::text NOT NULL,
    teacher_id uuid,
    reviewed_by uuid,
    reviewed_at timestamp with time zone,
    ip_hash text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT teacher_applications_status_check CHECK ((status = ANY (ARRAY['pending'::text, 'approved'::text, 'rejected'::text])))
);
-- Name: teacher_applications_id_seq; Type: SEQUENCE; Schema: public; Owner: -
CREATE SEQUENCE public.teacher_applications_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;
-- Name: teacher_applications_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
ALTER SEQUENCE public.teacher_applications_id_seq OWNED BY public.teacher_applications.id;
-- Name: teachers; Type: TABLE; Schema: public; Owner: -
CREATE TABLE public.teachers (
    id uuid NOT NULL,
    slug text NOT NULL,
    display_name text NOT NULL,
    title text,
    bio text,
    subjects text[] DEFAULT '{}'::text[] NOT NULL,
    levels text[] DEFAULT '{O,A}'::text[] NOT NULL,
    city text,
    photo_path text,
    class_code text NOT NULL,
    rate_per_student integer DEFAULT 500 NOT NULL,
    checks_per_student integer DEFAULT 20 NOT NULL,
    is_public boolean DEFAULT true NOT NULL,
    verified boolean DEFAULT false NOT NULL,
    billing_status text DEFAULT 'active'::text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    theme jsonb DEFAULT '{}'::jsonb NOT NULL,
    setup_fee integer DEFAULT 0 NOT NULL,
    CONSTRAINT teachers_billing_status_check CHECK ((billing_status = ANY (ARRAY['active'::text, 'overdue'::text, 'paused'::text]))),
    CONSTRAINT teachers_checks_per_student_check CHECK (((checks_per_student >= 0) AND (checks_per_student <= 500))),
    CONSTRAINT teachers_rate_per_student_check CHECK ((rate_per_student >= 0)),
    CONSTRAINT teachers_setup_fee_check CHECK ((setup_fee >= 0)),
    CONSTRAINT teachers_slug_check CHECK ((slug ~ '^[a-z0-9-]{2,60}$'::text))
);
-- Name: test_marks; Type: TABLE; Schema: public; Owner: -
CREATE TABLE public.test_marks (
    id bigint NOT NULL,
    teacher_id uuid NOT NULL,
    student_id uuid NOT NULL,
    title text NOT NULL,
    on_date date DEFAULT CURRENT_DATE NOT NULL,
    marks numeric(5,1) NOT NULL,
    max_marks integer NOT NULL,
    comment text,
    CONSTRAINT test_marks_check CHECK (((marks >= (0)::numeric) AND (marks <= (max_marks)::numeric))),
    CONSTRAINT test_marks_comment_check CHECK ((char_length(comment) <= 400)),
    CONSTRAINT test_marks_max_marks_check CHECK (((max_marks >= 1) AND (max_marks <= 300))),
    CONSTRAINT test_marks_title_check CHECK (((char_length(title) >= 1) AND (char_length(title) <= 120)))
);
-- Name: test_marks_id_seq; Type: SEQUENCE; Schema: public; Owner: -
CREATE SEQUENCE public.test_marks_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;
-- Name: test_marks_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
ALTER SEQUENCE public.test_marks_id_seq OWNED BY public.test_marks.id;
-- Name: invoices id; Type: DEFAULT; Schema: public; Owner: -
ALTER TABLE ONLY public.invoices ALTER COLUMN id SET DEFAULT nextval('public.invoices_id_seq'::regclass);
-- Name: lectures id; Type: DEFAULT; Schema: public; Owner: -
ALTER TABLE ONLY public.lectures ALTER COLUMN id SET DEFAULT nextval('public.lectures_id_seq'::regclass);
-- Name: live_classes id; Type: DEFAULT; Schema: public; Owner: -
ALTER TABLE ONLY public.live_classes ALTER COLUMN id SET DEFAULT nextval('public.live_classes_id_seq'::regclass);
-- Name: teacher_applications id; Type: DEFAULT; Schema: public; Owner: -
ALTER TABLE ONLY public.teacher_applications ALTER COLUMN id SET DEFAULT nextval('public.teacher_applications_id_seq'::regclass);
-- Name: test_marks id; Type: DEFAULT; Schema: public; Owner: -
ALTER TABLE ONLY public.test_marks ALTER COLUMN id SET DEFAULT nextval('public.test_marks_id_seq'::regclass);
-- Name: attendance attendance_pkey; Type: CONSTRAINT; Schema: public; Owner: -
ALTER TABLE ONLY public.attendance
    ADD CONSTRAINT attendance_pkey PRIMARY KEY (teacher_id, on_date, student_id);
-- Name: class_members class_members_pkey; Type: CONSTRAINT; Schema: public; Owner: -
ALTER TABLE ONLY public.class_members
    ADD CONSTRAINT class_members_pkey PRIMARY KEY (teacher_id, student_id);
-- Name: invoices invoices_once; Type: CONSTRAINT; Schema: public; Owner: -
ALTER TABLE ONLY public.invoices
    ADD CONSTRAINT invoices_once UNIQUE (teacher_id, month, kind);
-- Name: invoices invoices_pkey; Type: CONSTRAINT; Schema: public; Owner: -
ALTER TABLE ONLY public.invoices
    ADD CONSTRAINT invoices_pkey PRIMARY KEY (id);
-- Name: lecture_progress lecture_progress_pkey; Type: CONSTRAINT; Schema: public; Owner: -
ALTER TABLE ONLY public.lecture_progress
    ADD CONSTRAINT lecture_progress_pkey PRIMARY KEY (student_id, lecture_id);
-- Name: lectures lectures_pkey; Type: CONSTRAINT; Schema: public; Owner: -
ALTER TABLE ONLY public.lectures
    ADD CONSTRAINT lectures_pkey PRIMARY KEY (id);
-- Name: live_classes live_classes_pkey; Type: CONSTRAINT; Schema: public; Owner: -
ALTER TABLE ONLY public.live_classes
    ADD CONSTRAINT live_classes_pkey PRIMARY KEY (id);
-- Name: teacher_applications teacher_applications_pkey; Type: CONSTRAINT; Schema: public; Owner: -
ALTER TABLE ONLY public.teacher_applications
    ADD CONSTRAINT teacher_applications_pkey PRIMARY KEY (id);
-- Name: teachers teachers_class_code_key; Type: CONSTRAINT; Schema: public; Owner: -
ALTER TABLE ONLY public.teachers
    ADD CONSTRAINT teachers_class_code_key UNIQUE (class_code);
-- Name: teachers teachers_pkey; Type: CONSTRAINT; Schema: public; Owner: -
ALTER TABLE ONLY public.teachers
    ADD CONSTRAINT teachers_pkey PRIMARY KEY (id);
-- Name: teachers teachers_slug_key; Type: CONSTRAINT; Schema: public; Owner: -
ALTER TABLE ONLY public.teachers
    ADD CONSTRAINT teachers_slug_key UNIQUE (slug);
-- Name: test_marks test_marks_pkey; Type: CONSTRAINT; Schema: public; Owner: -
ALTER TABLE ONLY public.test_marks
    ADD CONSTRAINT test_marks_pkey PRIMARY KEY (id);
-- Name: test_marks test_marks_teacher_id_student_id_title_on_date_key; Type: CONSTRAINT; Schema: public; Owner: -
ALTER TABLE ONLY public.test_marks
    ADD CONSTRAINT test_marks_teacher_id_student_id_title_on_date_key UNIQUE (teacher_id, student_id, title, on_date);
-- Name: attendance_student_id_on_date_idx; Type: INDEX; Schema: public; Owner: -
CREATE INDEX attendance_student_id_on_date_idx ON public.attendance USING btree (student_id, on_date DESC);
-- Name: class_members_student_id_idx; Type: INDEX; Schema: public; Owner: -
CREATE INDEX class_members_student_id_idx ON public.class_members USING btree (student_id) WHERE (status = 'active'::text);
-- Name: lecture_progress_lecture_id_idx; Type: INDEX; Schema: public; Owner: -
CREATE INDEX lecture_progress_lecture_id_idx ON public.lecture_progress USING btree (lecture_id);
-- Name: live_classes_teacher_id_starts_at_idx; Type: INDEX; Schema: public; Owner: -
CREATE INDEX live_classes_teacher_id_starts_at_idx ON public.live_classes USING btree (teacher_id, starts_at);
-- Name: test_marks_student_id_on_date_idx; Type: INDEX; Schema: public; Owner: -
CREATE INDEX test_marks_student_id_on_date_idx ON public.test_marks USING btree (student_id, on_date DESC);
-- Name: live_classes tell_class; Type: TRIGGER; Schema: public; Owner: -
CREATE TRIGGER tell_class AFTER INSERT ON public.live_classes FOR EACH ROW EXECUTE FUNCTION public.tell_class();
-- Name: attendance attendance_student_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
ALTER TABLE ONLY public.attendance
    ADD CONSTRAINT attendance_student_id_fkey FOREIGN KEY (student_id) REFERENCES public.profiles(id) ON DELETE CASCADE;
-- Name: attendance attendance_teacher_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
ALTER TABLE ONLY public.attendance
    ADD CONSTRAINT attendance_teacher_id_fkey FOREIGN KEY (teacher_id) REFERENCES public.teachers(id) ON DELETE CASCADE;
-- Name: class_members class_members_student_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
ALTER TABLE ONLY public.class_members
    ADD CONSTRAINT class_members_student_id_fkey FOREIGN KEY (student_id) REFERENCES public.profiles(id) ON DELETE CASCADE;
-- Name: class_members class_members_teacher_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
ALTER TABLE ONLY public.class_members
    ADD CONSTRAINT class_members_teacher_id_fkey FOREIGN KEY (teacher_id) REFERENCES public.teachers(id) ON DELETE CASCADE;
-- Name: invoices invoices_payment_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
ALTER TABLE ONLY public.invoices
    ADD CONSTRAINT invoices_payment_id_fkey FOREIGN KEY (payment_id) REFERENCES public.payments(id) ON DELETE SET NULL;
-- Name: invoices invoices_teacher_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
ALTER TABLE ONLY public.invoices
    ADD CONSTRAINT invoices_teacher_id_fkey FOREIGN KEY (teacher_id) REFERENCES public.teachers(id) ON DELETE CASCADE;
-- Name: lecture_progress lecture_progress_lecture_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
ALTER TABLE ONLY public.lecture_progress
    ADD CONSTRAINT lecture_progress_lecture_id_fkey FOREIGN KEY (lecture_id) REFERENCES public.lectures(id) ON DELETE CASCADE;
-- Name: lecture_progress lecture_progress_student_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
ALTER TABLE ONLY public.lecture_progress
    ADD CONSTRAINT lecture_progress_student_id_fkey FOREIGN KEY (student_id) REFERENCES public.profiles(id) ON DELETE CASCADE;
-- Name: lectures lectures_subject_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
ALTER TABLE ONLY public.lectures
    ADD CONSTRAINT lectures_subject_id_fkey FOREIGN KEY (subject_id) REFERENCES public.subjects(id);
-- Name: lectures lectures_teacher_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
ALTER TABLE ONLY public.lectures
    ADD CONSTRAINT lectures_teacher_id_fkey FOREIGN KEY (teacher_id) REFERENCES public.teachers(id) ON DELETE CASCADE;
-- Name: live_classes live_classes_teacher_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
ALTER TABLE ONLY public.live_classes
    ADD CONSTRAINT live_classes_teacher_id_fkey FOREIGN KEY (teacher_id) REFERENCES public.teachers(id) ON DELETE CASCADE;
-- Name: teacher_applications teacher_applications_reviewed_by_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
ALTER TABLE ONLY public.teacher_applications
    ADD CONSTRAINT teacher_applications_reviewed_by_fkey FOREIGN KEY (reviewed_by) REFERENCES public.profiles(id);
-- Name: teacher_applications teacher_applications_teacher_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
ALTER TABLE ONLY public.teacher_applications
    ADD CONSTRAINT teacher_applications_teacher_id_fkey FOREIGN KEY (teacher_id) REFERENCES public.teachers(id) ON DELETE SET NULL;
-- Name: teachers teachers_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
ALTER TABLE ONLY public.teachers
    ADD CONSTRAINT teachers_id_fkey FOREIGN KEY (id) REFERENCES public.profiles(id) ON DELETE CASCADE;
-- Name: test_marks test_marks_student_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
ALTER TABLE ONLY public.test_marks
    ADD CONSTRAINT test_marks_student_id_fkey FOREIGN KEY (student_id) REFERENCES public.profiles(id) ON DELETE CASCADE;
-- Name: test_marks test_marks_teacher_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
ALTER TABLE ONLY public.test_marks
    ADD CONSTRAINT test_marks_teacher_id_fkey FOREIGN KEY (teacher_id) REFERENCES public.teachers(id) ON DELETE CASCADE;
-- Name: teacher_applications apps_admin; Type: POLICY; Schema: public; Owner: -
CREATE POLICY apps_admin ON public.teacher_applications TO authenticated USING (public.is_admin()) WITH CHECK (public.is_admin());
-- Name: attendance att_read; Type: POLICY; Schema: public; Owner: -
CREATE POLICY att_read ON public.attendance FOR SELECT TO authenticated USING (((student_id = ( SELECT auth.uid() AS uid)) OR (teacher_id = ( SELECT auth.uid() AS uid)) OR public.is_admin()));
-- Name: attendance; Type: ROW SECURITY; Schema: public; Owner: -
ALTER TABLE public.attendance ENABLE ROW LEVEL SECURITY;
-- Name: class_members class_admin; Type: POLICY; Schema: public; Owner: -
CREATE POLICY class_admin ON public.class_members TO authenticated USING (public.is_admin()) WITH CHECK (public.is_admin());
-- Name: class_members; Type: ROW SECURITY; Schema: public; Owner: -
ALTER TABLE public.class_members ENABLE ROW LEVEL SECURITY;
-- Name: class_members class_read; Type: POLICY; Schema: public; Owner: -
CREATE POLICY class_read ON public.class_members FOR SELECT TO authenticated USING (((student_id = auth.uid()) OR (teacher_id = auth.uid()) OR public.is_admin()));
-- Name: invoices inv_admin; Type: POLICY; Schema: public; Owner: -
CREATE POLICY inv_admin ON public.invoices TO authenticated USING (public.is_admin()) WITH CHECK (public.is_admin());
-- Name: invoices inv_read; Type: POLICY; Schema: public; Owner: -
CREATE POLICY inv_read ON public.invoices FOR SELECT TO authenticated USING (((teacher_id = auth.uid()) OR public.is_admin()));
-- Name: invoices; Type: ROW SECURITY; Schema: public; Owner: -
ALTER TABLE public.invoices ENABLE ROW LEVEL SECURITY;
-- Name: lecture_progress; Type: ROW SECURITY; Schema: public; Owner: -
ALTER TABLE public.lecture_progress ENABLE ROW LEVEL SECURITY;
-- Name: lectures; Type: ROW SECURITY; Schema: public; Owner: -
ALTER TABLE public.lectures ENABLE ROW LEVEL SECURITY;
-- Name: lectures lectures_own; Type: POLICY; Schema: public; Owner: -
CREATE POLICY lectures_own ON public.lectures TO authenticated USING (((teacher_id = auth.uid()) OR public.is_admin())) WITH CHECK ((((teacher_id = auth.uid()) AND public.is_teacher()) OR public.is_admin()));
-- Name: live_classes; Type: ROW SECURITY; Schema: public; Owner: -
ALTER TABLE public.live_classes ENABLE ROW LEVEL SECURITY;
-- Name: live_classes live_own; Type: POLICY; Schema: public; Owner: -
CREATE POLICY live_own ON public.live_classes TO authenticated USING (((teacher_id = ( SELECT auth.uid() AS uid)) OR public.is_admin())) WITH CHECK (((teacher_id = ( SELECT auth.uid() AS uid)) AND public.is_teacher()));
-- Name: lecture_progress own progress; Type: POLICY; Schema: public; Owner: -
CREATE POLICY "own progress" ON public.lecture_progress FOR SELECT TO authenticated USING ((student_id = auth.uid()));
-- Name: teacher_applications; Type: ROW SECURITY; Schema: public; Owner: -
ALTER TABLE public.teacher_applications ENABLE ROW LEVEL SECURITY;
-- Name: teachers; Type: ROW SECURITY; Schema: public; Owner: -
ALTER TABLE public.teachers ENABLE ROW LEVEL SECURITY;
-- Name: teachers teachers_admin; Type: POLICY; Schema: public; Owner: -
CREATE POLICY teachers_admin ON public.teachers TO authenticated USING (public.is_admin()) WITH CHECK (public.is_admin());
-- Name: teachers teachers_read; Type: POLICY; Schema: public; Owner: -
CREATE POLICY teachers_read ON public.teachers FOR SELECT TO authenticated USING (((id = auth.uid()) OR public.is_admin()));
-- Name: test_marks; Type: ROW SECURITY; Schema: public; Owner: -
ALTER TABLE public.test_marks ENABLE ROW LEVEL SECURITY;
-- Name: test_marks tst_del; Type: POLICY; Schema: public; Owner: -
CREATE POLICY tst_del ON public.test_marks FOR DELETE TO authenticated USING ((teacher_id = ( SELECT auth.uid() AS uid)));
-- Name: test_marks tst_read; Type: POLICY; Schema: public; Owner: -
CREATE POLICY tst_read ON public.test_marks FOR SELECT TO authenticated USING (((student_id = ( SELECT auth.uid() AS uid)) OR (teacher_id = ( SELECT auth.uid() AS uid)) OR public.is_admin()));
-- Name: TABLE attendance; Type: ACL; Schema: public; Owner: -
GRANT SELECT ON TABLE public.attendance TO authenticated;
GRANT ALL ON TABLE public.attendance TO service_role;
-- Name: TABLE class_members; Type: ACL; Schema: public; Owner: -
GRANT ALL ON TABLE public.class_members TO service_role;
GRANT SELECT ON TABLE public.class_members TO authenticated;
-- Name: TABLE invoices; Type: ACL; Schema: public; Owner: -
GRANT ALL ON TABLE public.invoices TO service_role;
GRANT SELECT,UPDATE ON TABLE public.invoices TO authenticated;
-- Name: SEQUENCE invoices_id_seq; Type: ACL; Schema: public; Owner: -
GRANT SELECT,USAGE ON SEQUENCE public.invoices_id_seq TO service_role;
-- Name: TABLE lecture_progress; Type: ACL; Schema: public; Owner: -
GRANT SELECT ON TABLE public.lecture_progress TO authenticated;
GRANT ALL ON TABLE public.lecture_progress TO service_role;
-- Name: TABLE lectures; Type: ACL; Schema: public; Owner: -
GRANT ALL ON TABLE public.lectures TO service_role;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE public.lectures TO authenticated;
-- Name: SEQUENCE lectures_id_seq; Type: ACL; Schema: public; Owner: -
GRANT SELECT,USAGE ON SEQUENCE public.lectures_id_seq TO service_role;
GRANT USAGE ON SEQUENCE public.lectures_id_seq TO authenticated;
-- Name: TABLE live_classes; Type: ACL; Schema: public; Owner: -
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE public.live_classes TO authenticated;
GRANT ALL ON TABLE public.live_classes TO service_role;
-- Name: SEQUENCE live_classes_id_seq; Type: ACL; Schema: public; Owner: -
GRANT USAGE ON SEQUENCE public.live_classes_id_seq TO authenticated;
GRANT SELECT,USAGE ON SEQUENCE public.live_classes_id_seq TO service_role;
-- Name: TABLE teacher_applications; Type: ACL; Schema: public; Owner: -
GRANT ALL ON TABLE public.teacher_applications TO service_role;
GRANT SELECT ON TABLE public.teacher_applications TO authenticated;
-- Name: SEQUENCE teacher_applications_id_seq; Type: ACL; Schema: public; Owner: -
GRANT SELECT,USAGE ON SEQUENCE public.teacher_applications_id_seq TO service_role;
-- Name: TABLE teachers; Type: ACL; Schema: public; Owner: -
GRANT ALL ON TABLE public.teachers TO service_role;
GRANT SELECT,UPDATE ON TABLE public.teachers TO authenticated;
-- Name: TABLE test_marks; Type: ACL; Schema: public; Owner: -
GRANT SELECT,DELETE ON TABLE public.test_marks TO authenticated;
GRANT ALL ON TABLE public.test_marks TO service_role;
-- Name: SEQUENCE test_marks_id_seq; Type: ACL; Schema: public; Owner: -
GRANT SELECT,USAGE ON SEQUENCE public.test_marks_id_seq TO service_role;
-- PostgreSQL database dump complete

create sequence public.teacher_code_seq start 101;  -- the NXT- codes

-- ===== Part 2: functions only for these features =====
CREATE OR REPLACE FUNCTION public.admin_teachers()
 RETURNS TABLE(id uuid, code text, slug text, name text, email text, phone text, class_code text, rate integer, checks_per_student integer, billing_status text, verified boolean, is_public boolean, students integer, unpaid integer, status text, created_at timestamp with time zone)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not public.is_admin() then raise exception 'admins only'; end if;
  return query
  select t.id, p.code, t.slug, t.display_name, p.email, p.phone, t.class_code, t.rate_per_student, t.checks_per_student,
         t.billing_status, t.verified, t.is_public,
         (select count(*)::int from public.class_members cm where cm.teacher_id = t.id and cm.status = 'active'),
         (select coalesce(sum(i.amount_pkr), 0)::int from public.invoices i where i.teacher_id = t.id and i.status = 'unpaid'),
         p.status, t.created_at
  from public.teachers t join public.profiles p on p.id = t.id order by t.created_at desc;
end $function$
;

CREATE OR REPLACE FUNCTION public.bill_setup(p_teacher uuid, p_amount integer)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not public.is_admin() then raise exception 'admins only'; end if;
  if p_amount is null or p_amount < 1 or p_amount > 5000000 then raise exception 'amount'; end if;
  if exists (select 1 from public.invoices where teacher_id = p_teacher and kind = 'setup') then raise exception 'already billed'; end if;
  update public.teachers set setup_fee = p_amount where id = p_teacher;
  insert into public.invoices (teacher_id, month, students, rate, amount_pkr, kind) values (p_teacher, date_trunc('month', now())::date, 0, 0, p_amount, 'setup');
  insert into public.notifications (recipient_id, kind, title, body, link) values (p_teacher, 'payment', 'Setup invoice', 'Rs ' || p_amount || ', paid once.', '/#billing');
  insert into public.audit_log (actor_id, action, target, detail) values (auth.uid(), 'invoice.setup', p_teacher::text, jsonb_build_object('amount', p_amount));
end $function$
;

CREATE OR REPLACE FUNCTION public.generate_invoices(p_month date)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare m date := date_trunc('month', p_month)::date; n int;
begin
  if not public.is_admin() then raise exception 'admins only'; end if;
  insert into public.invoices (teacher_id, month, students, rate, amount_pkr)
  select t.id, m, c.n, t.rate_per_student, c.n * t.rate_per_student
  from public.teachers t
  join lateral (select count(*)::int n from public.class_members cm
                where cm.teacher_id = t.id and cm.joined_at < (m + interval '1 month')
                  and (cm.removed_at is null or cm.removed_at >= m)) c on c.n > 0
  on conflict (teacher_id, month, kind) do nothing;
  get diagnostics n = row_count;
  insert into public.notifications (recipient_id, kind, title, body, link)
  select i.teacher_id, 'payment', 'Invoice for ' || to_char(m, 'Mon YYYY'), i.students || ' students × Rs ' || i.rate || ' = Rs ' || i.amount_pkr, '/#billing'
  from public.invoices i where i.month = m and i.kind = 'monthly' and i.created_at > now() - interval '1 minute';
  insert into public.audit_log (actor_id, action, target) values (auth.uid(), 'invoices.generate', m::text);
  return n;
end $function$
;

CREATE OR REPLACE FUNCTION public.get_lecture(p_id bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare l public.lectures; ok boolean;
begin
  select * into l from public.lectures where id = p_id and published;
  if l.id is null or auth.uid() is null then return null; end if;
  ok := public.is_admin() or l.teacher_id = auth.uid() or public.teaches_me(l.teacher_id)
        or (l.audience = 'subscribers' and (select e.lectures from public.entitlement(auth.uid()) e));
  if not ok then return null; end if;
  -- the ID is sent reversed and shifted; the player undoes it, so it never sits in the page as plain text
  return jsonb_build_object('t', l.title, 'v', translate(reverse(l.youtube_id),
    'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_',
    'NOPQRSTUVWXYZABCDEFGHIJKLMnopqrstuvwxyzabcdefghijklm5678901234_-'));
end $function$
;

CREATE OR REPLACE FUNCTION public.join_class(p_code text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare t public.teachers; me uuid := auth.uid();
begin
  if me is null then raise exception 'sign in first'; end if;
  if public.my_role() <> 'student' then return jsonb_build_object('ok', false, 'reason', 'not_student'); end if;
  select * into t from public.teachers where class_code = upper(trim(p_code));
  if t.id is null then return jsonb_build_object('ok', false, 'reason', 'code'); end if;
  insert into public.class_members (teacher_id, student_id) values (t.id, me)
  on conflict (teacher_id, student_id) do update set status = 'active', removed_at = null, joined_at = now();
  insert into public.notifications (recipient_id, kind, title, body, link)
  select t.id, 'class', 'New student in your class', p.full_name || ' (' || p.code || ') joined with your class code.', '/#students'
  from public.profiles p where p.id = me;
  return jsonb_build_object('ok', true, 'teacher', t.display_name, 'slug', t.slug);
end $function$
;

CREATE OR REPLACE FUNCTION public.join_live(p_id bigint)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare l public.live_classes;
begin
  select * into l from public.live_classes where id = p_id;
  if l.id is null or not public.teaches_me(l.teacher_id) then raise exception 'not allowed'; end if;
  if now() < l.starts_at - interval '10 minutes' or now() > l.starts_at + make_interval(mins => l.duration_min) then raise exception 'not open'; end if;
  insert into public.attendance (teacher_id, student_id, on_date, status, source)
  values (l.teacher_id, auth.uid(), (l.starts_at at time zone 'Asia/Karachi')::date, case when now() > l.starts_at + interval '10 minutes' then 'late' else 'present' end, 'live')
  on conflict do nothing;
  return l.link;
end $function$
;

CREATE OR REPLACE FUNCTION public.leave_class(p_slug text)
 RETURNS void
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  update public.class_members cm set status = 'removed', removed_at = now()
  from public.teachers t where t.id = cm.teacher_id and t.slug = p_slug and cm.student_id = auth.uid()
$function$
;

CREATE OR REPLACE FUNCTION public.list_lectures(p_subject integer DEFAULT NULL::integer)
 RETURNS TABLE(id bigint, title text, topic text, duration_min integer, subject_id integer, subject text, level text, teacher text, teacher_slug text, created_at timestamp with time zone, can_play boolean)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select l.id, l.title, l.topic, l.duration_min, s.id, s.name, s.level, coalesce(t.display_name, 'Nexlyr Solutions'), t.slug, l.created_at,
         (case when auth.uid() is null then false
               when public.is_admin() or l.teacher_id = auth.uid() then true
               when l.audience = 'class' then public.teaches_me(l.teacher_id)
               else (select e.lectures from public.entitlement(auth.uid()) e) or public.teaches_me(l.teacher_id) end)
  from public.lectures l join public.subjects s on s.id = l.subject_id
  left join public.teachers t on t.id = l.teacher_id
  where l.published and (p_subject is null or l.subject_id = p_subject)
  order by s.level, s.sort, l.topic nulls last, l.created_at
$function$
;

CREATE OR REPLACE FUNCTION public.my_live()
 RETURNS TABLE(id bigint, title text, starts_at timestamp with time zone, duration_min integer, teacher text, open boolean)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select l.id, l.title, l.starts_at, l.duration_min, t.display_name,
         now() between l.starts_at - interval '10 minutes' and l.starts_at + make_interval(mins => l.duration_min)
  from public.live_classes l join public.teachers t on t.id = l.teacher_id
  where public.teaches_me(l.teacher_id) and l.starts_at + make_interval(mins => l.duration_min) > now() - interval '1 day'
  order by l.starts_at limit 50
$function$
;

CREATE OR REPLACE FUNCTION public.public_teachers()
 RETURNS TABLE(slug text, name text, title text, bio text, subjects text[], levels text[], city text, photo_path text, verified boolean, notes integer, lectures integer)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select t.slug, t.display_name, t.title, t.bio, t.subjects, t.levels, t.city, t.photo_path, t.verified,
         (select count(*)::int from public.notes n where n.teacher_id = t.id and n.published),
         (select count(*)::int from public.lectures l where l.teacher_id = t.id and l.published)
  from public.teachers t join public.profiles p on p.id = t.id
  where t.is_public and p.status = 'active'
  order by t.verified desc, t.display_name
$function$
;

CREATE OR REPLACE FUNCTION public.remove_student(p_student uuid)
 RETURNS void
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  update public.class_members set status = 'removed', removed_at = now()
  where teacher_id = auth.uid() and student_id = p_student
$function$
;

CREATE OR REPLACE FUNCTION public.save_marks(p_title text, p_date date, p_max integer, p_rows jsonb)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare n int;
begin
  if not public.is_teacher() then raise exception 'teachers only'; end if;
  insert into public.test_marks (teacher_id, student_id, title, on_date, marks, max_marks, comment)
  select auth.uid(), (r->>'id')::uuid, trim(p_title), p_date, (r->>'m')::numeric, p_max, nullif(left(r->>'c', 400), '')
  from jsonb_array_elements(p_rows) r where coalesce(r->>'m', '') <> '' and public.teaches((r->>'id')::uuid)
  on conflict (teacher_id, student_id, title, on_date) do update set marks = excluded.marks, max_marks = excluded.max_marks, comment = excluded.comment;
  get diagnostics n = row_count;
  insert into public.notifications (recipient_id, kind, title, body, link)
  select (r->>'id')::uuid, 'review', trim(p_title) || ' marks are in', (r->>'m') || ' / ' || p_max, '/portal#work'
  from jsonb_array_elements(p_rows) r where coalesce(r->>'m', '') <> '' and public.teaches((r->>'id')::uuid);
  return n;
end $function$
;

CREATE OR REPLACE FUNCTION public.save_register(p_date date, p_rows jsonb)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare n int;
begin
  if not public.is_teacher() then raise exception 'teachers only'; end if;
  insert into public.attendance (teacher_id, student_id, on_date, status)
  select auth.uid(), (r->>'id')::uuid, p_date, r->>'s' from jsonb_array_elements(p_rows) r
  where r->>'s' in ('present', 'late', 'absent') and public.teaches((r->>'id')::uuid)
  on conflict (teacher_id, on_date, student_id) do update set status = excluded.status, source = 'teacher';
  get diagnostics n = row_count; return n;
end $function$
;

CREATE OR REPLACE FUNCTION public.save_watch(p_lecture bigint, p_position integer, p_length integer, p_add integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare me uuid := auth.uid(); was public.lecture_progress; ad int; len int; pos int; fin timestamptz;
begin
  if me is null or public.my_role() <> 'student' then return jsonb_build_object('ok', false); end if;
  if public.get_lecture(p_lecture) is null then return jsonb_build_object('ok', false); end if;
  len := least(greatest(coalesce(p_length, 0), 0), 43200); pos := least(greatest(coalesce(p_position, 0), 0), greatest(len, 0));
  select * into was from public.lecture_progress where student_id = me and lecture_id = p_lecture for update;
  ad := least(greatest(coalesce(p_add, 0), 0), 90);
  if was.student_id is not null then ad := least(ad, ceil(extract(epoch from now() - was.updated_at))::int * 2); end if;   -- 2x speed is allowed
  fin := case when was.done_at is not null then was.done_at
              when len > 0 and pos >= len * 0.9 and coalesce(was.watched_s, 0) + ad >= len * 0.4 then now() end;
  insert into public.lecture_progress (student_id, lecture_id, position_s, watched_s, length_s, done_at)
  values (me, p_lecture, pos, ad, len, fin)
  on conflict (student_id, lecture_id) do update set position_s = excluded.position_s, watched_s = least(lecture_progress.watched_s + ad, 200000),
    length_s = greatest(excluded.length_s, lecture_progress.length_s), done_at = fin, updated_at = now();
  if ad > 0 then
    insert into public.study_days (student_id, day, seconds) values (me, (now() at time zone 'Asia/Karachi')::date, ad)
    on conflict (student_id, day) do update set seconds = least(study_days.seconds + ad, 86400);
  end if;
  return jsonb_build_object('ok', true, 'done', fin is not null);
end $function$
;

CREATE OR REPLACE FUNCTION public.set_my_teacher_photo(p_path text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if split_part(p_path, '/', 1) <> auth.uid()::text then raise exception 'not your file'; end if;
  update public.teachers set photo_path = p_path where id = auth.uid();
end $function$
;

CREATE OR REPLACE FUNCTION public.set_my_theme(p_theme jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not public.is_teacher() then raise exception 'teachers only'; end if;
  if coalesce(p_theme->>'bg', '') !~ '^#[0-9a-fA-F]{6}$' or coalesce(p_theme->>'ink', '') !~ '^#[0-9a-fA-F]{6}$' or coalesce(p_theme->>'accent', '') !~ '^#[0-9a-fA-F]{6}$'
     or coalesce(p_theme->>'font', '') not in ('poster', 'classic', 'clean', 'typewriter') then raise exception 'bad theme'; end if;
  update public.teachers set theme = jsonb_build_object('bg', p_theme->>'bg', 'ink', p_theme->>'ink', 'accent', p_theme->>'accent', 'font', p_theme->>'font', 'line', left(p_theme->>'line', 90))
  where id = auth.uid();
end $function$
;

CREATE OR REPLACE FUNCTION public.teacher_overview()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare t public.teachers; n int;
begin
  select * into t from public.teachers where id = auth.uid();
  if t.id is null then return null; end if;
  select count(*) into n from public.class_members where teacher_id = t.id and status = 'active';
  return jsonb_build_object(
    'name', t.display_name, 'slug', t.slug, 'class_code', t.class_code, 'rate', t.rate_per_student,
    'checks_per_student', t.checks_per_student, 'billing_status', t.billing_status,
    'students', n, 'this_month_bill', n * t.rate_per_student,
    'checks_this_month', (select count(*) from public.checks where teacher_id = t.id and created_at >= date_trunc('month', now()) and not is_demo),
    'avg_percent', (select round(avg(marks_awarded * 100.0 / max_marks)) from public.checks
                    where teacher_id = t.id and status = 'done' and created_at >= now() - interval '30 days'),
    'notes', (select count(*) from public.notes where teacher_id = t.id),
    'lectures', (select count(*) from public.lectures where teacher_id = t.id),
    'unpaid', (select coalesce(sum(amount_pkr), 0) from public.invoices where teacher_id = t.id and status = 'unpaid'));
end $function$
;

CREATE OR REPLACE FUNCTION public.teacher_site(p_slug text)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select jsonb_build_object('slug', t.slug, 'name', t.display_name, 'title', t.title, 'bio', t.bio, 'subjects', t.subjects, 'levels', t.levels, 'city', t.city,
    'photo', t.photo_path, 'verified', t.verified, 'theme', t.theme,
    'subject_names', (select coalesce(jsonb_agg(jsonb_build_object('name', s.name, 'code', s.code, 'level', s.level) order by s.level desc, s.sort), '[]') from public.subjects s where s.code = any (t.subjects)),
    'notes', (select coalesce(jsonb_agg(x), '[]') from (select n.id, n.title, n.topic, n.pages, n.visibility, s.name subject, s.code from public.notes n join public.subjects s on s.id = n.subject_id where n.teacher_id = t.id and n.published order by n.created_at desc limit 60) x),
    'lectures', (select coalesce(jsonb_agg(x), '[]') from (select l.title, l.topic, l.duration_min, s.name subject from public.lectures l join public.subjects s on s.id = l.subject_id where l.teacher_id = t.id and l.published order by l.created_at desc limit 60) x))
  from public.teachers t join public.profiles p on p.id = t.id where t.slug = p_slug and t.is_public and p.status = 'active'
$function$
;

CREATE OR REPLACE FUNCTION public.teacher_stats(p_days integer DEFAULT 30)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare me uuid := auth.uid(); n int := case when p_days in (7, 30, 90) then p_days else 30 end; t date := (now() at time zone 'Asia/Karachi')::date; r jsonb;
begin
  if not public.is_teacher() then raise exception 'teachers only'; end if;
  with mem as (select cm.student_id id, p.full_name nm, p.code, cm.joined_at from public.class_members cm join public.profiles p on p.id = cm.student_id where cm.teacher_id = me and cm.status = 'active'),
  days as (select g::date d, g::date > t - n cur from generate_series(t - (n * 2 - 1), t, interval '1 day') g),
  ch as (select (c.created_at at time zone 'Asia/Karachi')::date d, c.created_at, c.marks_awarded m, c.max_marks x, c.subject_id, c.student_id from public.checks c join mem on mem.id = c.student_id
         where c.teacher_id = me and c.status = 'done' and not c.is_demo and c.marks_awarded is not null and c.created_at > now() - make_interval(days => n * 2 + 1)),
  att as (select a.on_date d, a.status, a.student_id from public.attendance a join mem on mem.id = a.student_id where a.teacher_id = me and a.on_date > t - n * 2),
  s as (select days.d, days.cur, (select round(avg(m * 100.0 / x)) from ch where ch.d = days.d) a, (select count(*) from ch where ch.d = days.d) c,
          (select count(distinct student_id) from ch where ch.d = days.d) ac, (select round(count(*) filter (where status <> 'absent') * 100.0 / nullif(count(*), 0)) from att where att.d = days.d) pr from days),
  wk as (select a.id, a.due_at, mem.id st, sub.submitted_at from public.assignments a cross join mem left join public.submissions sub on sub.assignment_id = a.id and sub.student_id = mem.id
         where a.teacher_id = me and a.due_at between now() - make_interval(days => n) and now() and a.due_at > mem.joined_at)
  select jsonb_build_object('days', n, 'today', t,
    'now', jsonb_build_object('avg', (select round(avg(m * 100.0 / x)) from ch where d > t - n), 'checks', (select count(*) from ch where d > t - n), 'active', (select count(distinct student_id) from ch where d > t - n),
           'attendance', (select round(count(*) filter (where status <> 'absent') * 100.0 / nullif(count(*), 0)) from att where d > t - n)),
    'prev', jsonb_build_object('avg', (select round(avg(m * 100.0 / x)) from ch where d <= t - n), 'checks', (select count(*) from ch where d <= t - n and d > t - n * 2), 'active', (select count(distinct student_id) from ch where d <= t - n and d > t - n * 2),
           'attendance', (select round(count(*) filter (where status <> 'absent') * 100.0 / nullif(count(*), 0)) from att where d <= t - n)),
    'series', (select jsonb_agg(jsonb_build_object('d', d, 'avg', a, 'checks', c, 'active', ac, 'attendance', pr) order by d) from s where cur),
    'before', (select jsonb_agg(jsonb_build_object('d', d, 'avg', a, 'checks', c, 'active', ac, 'attendance', pr) order by d) from s where not cur),
    'handed', (select jsonb_build_object('due', count(*), 'in', count(submitted_at), 'late', count(*) filter (where submitted_at > due_at)) from wk),
    'bands', (select jsonb_build_array(count(*) filter (where p < 40), count(*) filter (where p >= 40 and p < 50), count(*) filter (where p >= 50 and p < 60), count(*) filter (where p >= 60 and p < 70), count(*) filter (where p >= 70 and p < 80), count(*) filter (where p >= 80))
              from (select m * 100.0 / x p from ch where d > t - n) q),
    'subjects', (select coalesce(jsonb_agg(q order by q.pct), '[]') from (select sb.name, sb.code, sb.level, count(*) n, round(avg(ch.m * 100.0 / ch.x)) pct from ch join public.subjects sb on sb.id = ch.subject_id where ch.d > t - n group by 1, 2, 3) q),
    'students', (select coalesce(jsonb_agg(q order by q.pct nulls first, q.name), '[]') from (select mem.id, mem.nm "name", mem.code,
          (select round(avg(m * 100.0 / x)) from ch where ch.student_id = mem.id and d > t - n) pct, (select round(avg(m * 100.0 / x)) from ch where ch.student_id = mem.id and d <= t - n) was,
          (select count(*) from ch where ch.student_id = mem.id and d > t - n) checks, (select max(created_at) from ch where ch.student_id = mem.id) last,
          (select round(count(*) filter (where status <> 'absent') * 100.0 / nullif(count(*), 0)) from att where att.student_id = mem.id and d > t - n) attendance,
          (select count(*) from wk where wk.st = mem.id and submitted_at is null) missing from mem) q),
    'lectures', (select coalesce(jsonb_agg(q), '[]') from (select l.id, l.title, count(lp.student_id) seen, count(lp.done_at) done, (select count(*) from mem) of from public.lectures l
          left join public.lecture_progress lp on lp.lecture_id = l.id and lp.student_id in (select id from mem) where l.teacher_id = me and l.published group by l.id, l.title order by max(l.created_at) desc limit 8) q)) into r;
  return r;
end $function$
;

CREATE OR REPLACE FUNCTION public.teacher_students()
 RETURNS TABLE(student_id uuid, code text, name text, phone text, level text, joined_at timestamp with time zone, checks_month integer, avg_percent integer, last_check timestamp with time zone)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select p.id, p.code, p.full_name, p.phone, p.level, cm.joined_at,
         (select count(*)::int from public.checks c where c.student_id = p.id and c.teacher_id = cm.teacher_id and c.created_at >= date_trunc('month', now())),
         (select round(avg(c.marks_awarded * 100.0 / c.max_marks))::int from public.checks c where c.student_id = p.id and c.status = 'done'),
         (select max(c.created_at) from public.checks c where c.student_id = p.id)
  from public.class_members cm join public.profiles p on p.id = cm.student_id
  where cm.teacher_id = auth.uid() and cm.status = 'active'
  order by p.full_name
$function$
;

CREATE OR REPLACE FUNCTION public.teaches(p_student uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select exists (select 1 from public.class_members
                 where teacher_id = auth.uid() and student_id = p_student and status = 'active')
$function$
;

CREATE OR REPLACE FUNCTION public.teaches_me(p_teacher uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select p_teacher is not null and exists (
    select 1 from public.class_members cm join public.teachers t on t.id = cm.teacher_id
    where cm.teacher_id = p_teacher and cm.student_id = auth.uid() and cm.status = 'active' and t.billing_status = 'active')
$function$
;

CREATE OR REPLACE FUNCTION public.update_my_teacher_page(p_title text, p_bio text, p_subjects text[], p_levels text[], p_city text, p_public boolean)
 RETURNS void
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  update public.teachers set title = left(p_title, 120), bio = left(p_bio, 1500), subjects = p_subjects[1:30],
    levels = p_levels[1:2], city = left(p_city, 60), is_public = coalesce(p_public, is_public)
  where id = auth.uid()
$function$
;



-- who may call them
-- admin_teachers: {postgres=X/postgres,authenticated=X/postgres,service_role=X/postgres}
-- bill_setup: {postgres=X/postgres,authenticated=X/postgres,service_role=X/postgres}
-- generate_invoices: {=X/postgres,postgres=X/postgres,authenticated=X/postgres}
-- get_lecture: {=X/postgres,postgres=X/postgres,authenticated=X/postgres}
-- is_teacher: {=X/postgres,postgres=X/postgres,anon=X/postgres,authenticated=X/postgres}
-- join_class: {postgres=X/postgres,authenticated=X/postgres,service_role=X/postgres}
-- join_live: {postgres=X/postgres,authenticated=X/postgres,service_role=X/postgres}
-- leave_class: {postgres=X/postgres,authenticated=X/postgres,service_role=X/postgres}
-- list_lectures: {=X/postgres,postgres=X/postgres,anon=X/postgres,authenticated=X/postgres}
-- my_live: {postgres=X/postgres,authenticated=X/postgres,service_role=X/postgres}
-- public_teachers: {=X/postgres,postgres=X/postgres,anon=X/postgres,authenticated=X/postgres}
-- remove_student: {postgres=X/postgres,authenticated=X/postgres,service_role=X/postgres}
-- save_marks: {postgres=X/postgres,authenticated=X/postgres,service_role=X/postgres}
-- save_register: {postgres=X/postgres,authenticated=X/postgres,service_role=X/postgres}
-- save_watch: {postgres=X/postgres,authenticated=X/postgres}
-- set_my_teacher_photo: {postgres=X/postgres,authenticated=X/postgres,service_role=X/postgres}
-- set_my_theme: {postgres=X/postgres,authenticated=X/postgres,service_role=X/postgres}
-- teacher_overview: {postgres=X/postgres,authenticated=X/postgres,service_role=X/postgres}
-- teacher_site: {=X/postgres,postgres=X/postgres,anon=X/postgres,authenticated=X/postgres}
-- teacher_stats: {postgres=X/postgres,authenticated=X/postgres}
-- teacher_students: {postgres=X/postgres,authenticated=X/postgres,service_role=X/postgres}
-- teaches: {=X/postgres,postgres=X/postgres,authenticated=X/postgres}
-- teaches_me: {=X/postgres,postgres=X/postgres,authenticated=X/postgres}
-- update_my_teacher_page: {postgres=X/postgres,authenticated=X/postgres,service_role=X/postgres}

-- ===== Part 3: shared functions, old versions =====
CREATE OR REPLACE FUNCTION public.entitlement(p_student uuid)
 RETURNS TABLE(plan_id text, plan_name text, source text, teacher_id uuid, checks_limit integer, max_marks integer, lectures boolean, photo_answers boolean, members_notes boolean, ends_at timestamp with time zone)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  with subs as (
    select p.*, s.starts_at, (select max(x.ends_at) from public.subscriptions x where x.student_id = p_student and x.plan_id = p.id and x.status = 'active') last_day,
      (p.whole_period and (select coalesce(sum(units), 0) from public.checks c where c.student_id = p_student and c.status <> 'failed' and not c.is_demo and c.created_at >= s.starts_at)
        >= ceil(p.checks_per_month * case when public.has_friend_bonus(p_student) then 1.05 else 1 end)) empty
    from public.subscriptions s join public.plans p on p.id = s.plan_id
    where s.student_id = p_student and s.status = 'active' and now() between s.starts_at and s.ends_at
  ), paid as (
    select id, name, 'plan'::text src, null::uuid tid, checks_per_month lim, max_marks_per_check mm, subs.lectures lec, subs.photo_answers ph, subs.members_notes mn, last_day e
    from subs order by empty, checks_per_month desc, last_day desc limit 1
  ), cls as (
    select 'academy'::text, coalesce(pl.name, 'Academy'), 'class'::text, t.id, t.checks_per_student,
           null::int, true, true, true, null::timestamptz
    from public.class_members cm join public.teachers t on t.id = cm.teacher_id
    left join public.plans pl on pl.id = 'academy'
    where cm.student_id = p_student and cm.status = 'active' and t.billing_status = 'active'
    order by t.checks_per_student desc limit 1
  ), fr as (
    select id, name, 'free'::text, null::uuid, checks_per_month, max_marks_per_check,
           plans.lectures, plans.photo_answers, plans.members_notes, null::timestamptz
    from public.plans where id = 'free'
  ), best as (
    select * from (select * from paid union all select * from cls union all select * from fr) x order by x.lim desc nulls last limit 1
  )
  select id, name, src, tid, ceil(lim * case when public.has_friend_bonus(p_student) then 1.05 else 1 end)::int, mm, lec, ph, mn, e from best
$function$
;

CREATE OR REPLACE FUNCTION public.list_notes(p_level text DEFAULT NULL::text, p_subject integer DEFAULT NULL::integer, p_teacher text DEFAULT NULL::text, p_q text DEFAULT NULL::text, p_limit integer DEFAULT 200)
 RETURNS TABLE(id bigint, title text, topic text, summary text, pages integer, visibility text, created_at timestamp with time zone, subject_id integer, teacher text, teacher_slug text, file_path text, locked boolean, views integer)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  with acc as (select coalesce((select e.members_notes from public.entitlement(auth.uid()) e where auth.uid() is not null), false) m)
  select n.id, n.title, n.topic, n.summary, n.pages, n.visibility, n.created_at, n.subject_id,
         coalesce(t.display_name, 'Nexlyr Solutions'), t.slug,
         case when coalesce(n.visibility = 'public' or acc.m or public.teaches_me(n.teacher_id) or public.is_admin() or n.teacher_id = auth.uid(), false) then n.file_path end,
         not coalesce(n.visibility = 'public' or acc.m or public.teaches_me(n.teacher_id) or public.is_admin() or n.teacher_id = auth.uid(), false),
         n.views
  from public.notes n join public.subjects s on s.id = n.subject_id
  left join public.teachers t on t.id = n.teacher_id, acc
  where n.published and (t.id is null or t.is_public or public.teaches_me(t.id))
    and (p_level is null or s.level = p_level) and (p_subject is null or n.subject_id = p_subject)
    and (p_teacher is null or t.slug = p_teacher)
    and (p_q is null or n.title ilike '%' || p_q || '%' or n.topic ilike '%' || p_q || '%')
  order by n.created_at desc limit least(coalesce(p_limit, 200), 500)
$function$
;

CREATE OR REPLACE FUNCTION public.my_account()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare p public.profiles; e record; cls jsonb; w boolean;
begin
  select * into p from public.profiles where id = auth.uid();
  if p.id is null then return null; end if;
  select * into e from public.entitlement(p.id);
  select whole_period into w from public.plans where id = e.plan_id;
  select jsonb_agg(jsonb_build_object('teacher', t.display_name, 'slug', t.slug, 'joined', cm.joined_at))
    into cls from public.class_members cm join public.teachers t on t.id = cm.teacher_id
   where cm.student_id = p.id and cm.status = 'active';
  return jsonb_build_object(
    'id', p.id, 'code', p.code, 'role', p.role, 'name', p.full_name, 'email', p.email, 'phone', p.phone,
    'country', p.country, 'level', p.level, 'school', p.school, 'avatar', p.avatar_path,
    'plan', jsonb_build_object('id', e.plan_id, 'name', e.plan_name, 'source', e.source, 'ends_at', e.ends_at,
                               'checks_limit', e.checks_limit, 'max_marks', e.max_marks, 'lectures', e.lectures,
                               'photo_answers', e.photo_answers, 'whole_period', coalesce(w, false)),
    'checks_used', public.checks_used(p.id),
    'friends', (select count(*) from public.profiles f where f.invited_by = p.id and f.email_ok),
    'friend_bonus', public.has_friend_bonus(p.id),
    'classes', coalesce(cls, '[]'::jsonb),
    'pending_payments', (select count(*) from public.payments where student_id = p.id and status = 'pending'));
end $function$
;

CREATE OR REPLACE FUNCTION public.child_report_base(p_student uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not exists (select 1 from public.parent_links where parent_id = auth.uid() and student_id = p_student) then raise exception 'not allowed'; end if;
  return jsonb_build_object(
    'name', (select full_name from public.profiles where id = p_student),
    'plan', (select e.plan_name from public.entitlement(p_student) e),
    'checks_30', (select count(*) from public.checks where student_id = p_student and status = 'done' and not is_demo and created_at > now() - interval '30 days'),
    'avg_30', (select round(avg(marks_awarded * 100.0 / max_marks)) from public.checks where student_id = p_student and status = 'done' and not is_demo and created_at > now() - interval '30 days'),
    'avg_prev', (select round(avg(marks_awarded * 100.0 / max_marks)) from public.checks where student_id = p_student and status = 'done' and not is_demo and created_at between now() - interval '60 days' and now() - interval '30 days'),
    'subjects', (select coalesce(jsonb_agg(x order by x.pct), '[]') from (select s.name, s.code, count(*) n, round(avg(c.marks_awarded * 100.0 / c.max_marks)) pct
        from public.checks c join public.subjects s on s.id = c.subject_id where c.student_id = p_student and c.status = 'done' and not c.is_demo and c.created_at > now() - interval '90 days' group by 1, 2) x),
    'attendance', (select jsonb_build_object('present', count(*) filter (where status = 'present'), 'late', count(*) filter (where status = 'late'), 'absent', count(*) filter (where status = 'absent'))
        from public.attendance where student_id = p_student and on_date > current_date - 60),
    'absences', (select coalesce(jsonb_agg(jsonb_build_object('on', a.on_date, 'status', a.status, 'teacher', t.display_name) order by a.on_date desc), '[]')
        from (select * from public.attendance where student_id = p_student and status <> 'present' order by on_date desc limit 8) a join public.teachers t on t.id = a.teacher_id),
    'work', (select coalesce(jsonb_agg(x order by x.due desc), '[]') from (select a.title, a.due_at due, 'YourExaminer' teacher, a.max_marks "max", s.marks, s.feedback, s.submitted_at
        from public.assignments a left join public.submissions s on s.assignment_id = a.id and s.student_id = p_student
        where a.due_at > now() - interval '60 days' and (s.submitted_at is not null or public.work_is_for(a.level, a.student_id, a.due_at, p_student)) order by a.due_at desc limit 12) x),
    'tests', (select coalesce(jsonb_agg(x order by x."on" desc), '[]') from (select m.title, m.on_date "on", m.marks, m.max_marks "max", m.comment, t.display_name teacher
        from public.test_marks m join public.teachers t on t.id = m.teacher_id where m.student_id = p_student order by m.on_date desc limit 12) x),
    'plan_week', (select jsonb_build_object('done', count(*) filter (where done_at is not null), 'all', count(*)) from public.planner_tasks
        where student_id = p_student and day >= date_trunc('week', now())::date and day < date_trunc('week', now())::date + 7));
end $function$
;

CREATE OR REPLACE FUNCTION public.reserve_check(p_student uuid, p_subject integer, p_paper text, p_label text, p_question text, p_question_paths text[], p_max_marks integer, p_mark_scheme text, p_answer text, p_answer_paths text[], p_demo boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare e record; used int; s public.settings; spent numeric; new_id uuid;
begin
  if p_demo then return jsonb_build_object('ok', false, 'reason', 'not_ready'); end if;
  perform pg_advisory_xact_lock(hashtext('check:' || p_student));
  if exists (select 1 from public.profiles where id = p_student and role = 'student' and not email_ok) then return jsonb_build_object('ok', false, 'reason', 'confirm_email'); end if;
  select * into s from public.settings where id = 1;
  if exists (select 1 from public.profiles where id = p_student and status <> 'active') then return jsonb_build_object('ok', false, 'reason', 'suspended'); end if;
  if s.ai_paused then return jsonb_build_object('ok', false, 'reason', 'paused', 'message', s.pause_message); end if;
  select coalesce(sum(cost_pkr), 0) into spent from public.checks where created_at >= date_trunc('month', now());
  if spent >= s.monthly_budget_pkr then return jsonb_build_object('ok', false, 'reason', 'paused', 'message', s.pause_message); end if;
  select * into e from public.entitlement(p_student);
  used := public.checks_used(p_student);
  if used >= e.checks_limit then return jsonb_build_object('ok', false, 'reason', 'quota', 'used', used, 'limit', e.checks_limit, 'plan', e.plan_name); end if;
  if e.max_marks is not null and p_max_marks > e.max_marks then return jsonb_build_object('ok', false, 'reason', 'too_long', 'max', e.max_marks, 'plan', e.plan_name); end if;
  if coalesce(array_length(p_answer_paths, 1), 0) > 0 and not e.photo_answers then return jsonb_build_object('ok', false, 'reason', 'photos', 'plan', e.plan_name); end if;
  insert into public.checks (student_id, subject_id, paper, question_label, question, question_paths, max_marks, mark_scheme, answer_text, answer_paths, source, teacher_id, is_demo)
  values (p_student, p_subject, left(p_paper, 120), left(p_label, 40), left(p_question, 300000), coalesce(p_question_paths, '{}'), p_max_marks, left(p_mark_scheme, 300000), left(p_answer, 300000), coalesce(p_answer_paths, '{}'), e.source, e.teacher_id, false)
  returning id into new_id;
  return jsonb_build_object('ok', true, 'id', new_id, 'used', used + 1, 'limit', e.checks_limit, 'source', e.source, 'teacher_id', e.teacher_id);
end $function$
;

CREATE OR REPLACE FUNCTION public.send_paper(p jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  me uuid := auth.uid(); e record; s public.settings; m jsonb; used int; new_id uuid; who text;
  d int := least(100, greatest(1, coalesce((p->>'depth')::int, 40)));
  mx int := coalesce((p->>'max_marks')::int, 0);
  ans text := left(coalesce(p->>'answer', ''), 300000); que text := left(coalesce(p->>'question', ''), 300000);
  ap text[]; qp text[]; n int; top int; pages int := least(200, greatest(0, coalesce((p->>'pages')::int, 0)));
begin
  if me is null then return jsonb_build_object('ok', false, 'reason', 'signin'); end if;
  if mx not between 1 and 300 then return jsonb_build_object('ok', false, 'reason', 'max_marks'); end if;
  select coalesce(array_agg(x), '{}') into ap from (select x from jsonb_array_elements_text(coalesce(p->'answer_paths', '[]')) x where x like me::text || '/%' limit 20) a;
  select coalesce(array_agg(x), '{}') into qp from (select x from jsonb_array_elements_text(coalesce(p->'question_paths', '[]')) x where x like me::text || '/%' limit 20) a;
  if btrim(ans) = '' and cardinality(ap) = 0 then return jsonb_build_object('ok', false, 'reason', 'answer'); end if;
  if btrim(que) = '' and cardinality(qp) = 0 then return jsonb_build_object('ok', false, 'reason', 'question'); end if;

  perform pg_advisory_xact_lock(hashtext('check:' || me));
  select full_name into who from public.profiles where id = me and status = 'active';
  if not found then return jsonb_build_object('ok', false, 'reason', 'suspended'); end if;
  if exists (select 1 from public.profiles where id = me and role = 'student' and not email_ok) then return jsonb_build_object('ok', false, 'reason', 'confirm_email'); end if;
  if (select count(*) from public.checks where student_id = me and created_at > now() - interval '1 minute') >= 6 then return jsonb_build_object('ok', false, 'reason', 'slow_down'); end if;
  select * into s from public.settings where id = 1;
  if s.ai_paused or (s.marking_on and (select coalesce(sum(cost_pkr), 0) from public.checks where created_at >= date_trunc('month', now())) >= s.monthly_budget_pkr)
    then return jsonb_build_object('ok', false, 'reason', 'paused', 'message', s.pause_message); end if;

  select * into e from public.entitlement(me);
  n := least(20, greatest(1, ceil(greatest(pages, cardinality(ap)) / 6.0)::int, ceil(char_length(ans) / 15000.0)::int));
  select max_pages into top from public.plans where id = e.plan_id;
  if top is not null and greatest(pages, cardinality(ap)) > top then return jsonb_build_object('ok', false, 'reason', 'pages', 'limit', top, 'plan', e.plan_name); end if;
  used := public.checks_used(me);
  if used + n > e.checks_limit then return jsonb_build_object('ok', false, 'reason', 'quota', 'used', used, 'limit', e.checks_limit, 'needs', n, 'plan', e.plan_name); end if;
  if cardinality(ap) > 0 and not e.photo_answers then return jsonb_build_object('ok', false, 'reason', 'photos', 'plan', e.plan_name); end if;
  if d > 40 then
    m := public.my_marking();
    if not (m->>'deep_open')::boolean or (m->>'deep_used')::int + n > (m->>'deep_limit')::int then
      return jsonb_build_object('ok', false, 'reason', 'deep', 'limit', m->'deep_limit', 'plan', e.plan_name); end if;
  end if;

  insert into public.checks (student_id, subject_id, paper, question_label, question, question_paths, max_marks, mark_scheme, answer_text, answer_paths, source, teacher_id, status, depth, units, task)
  values (me, (select id from public.subjects where id = (p->>'subject_id')::int), left(p->>'paper', 120), left(p->>'question_label', 40), que, qp, mx, left(coalesce(p->>'mark_scheme', ''), 300000), ans, ap, e.source, e.teacher_id, 'received', d, n, left(p->>'task', 20))
  returning id into new_id;
  if not s.marking_on then
    insert into public.notifications (recipient_id, kind, title, body, link)
    select id, 'report', 'A paper to mark', coalesce(who, 'A student') || ', out of ' || mx, '/#checks' from public.profiles where role = 'admin';
  end if;
  return jsonb_build_object('ok', true, 'id', new_id, 'on', s.marking_on, 'used', used + n, 'limit', e.checks_limit, 'units', n);
end $function$
;

CREATE OR REPLACE FUNCTION public.review_check(p_check uuid, p_marks numeric, p_comment text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare c public.checks;
begin
  select * into c from public.checks where id = p_check;
  if c.id is null then raise exception 'not found'; end if;
  if not (public.is_admin() or coalesce(public.teaches(c.student_id), false)) then raise exception 'not allowed'; end if;
  if p_marks < 0 or p_marks > c.max_marks then raise exception 'marks out of range'; end if;
  insert into public.check_reviews (check_id, reviewer_id, marks_awarded, comment) values (p_check, auth.uid(), p_marks, left(p_comment, 2000));
  if c.student_id is not null then
    insert into public.notifications (recipient_id, kind, title, body, link)
    values (c.student_id, 'review', 'Your teacher reviewed a check', 'Marked ' || p_marks || ' / ' || c.max_marks || coalesce(' — ' || left(p_comment, 120), ''), '/report?id=' || c.id);
  end if;
end $function$
;

CREATE OR REPLACE FUNCTION public.review_payment(p_id bigint, p_approve boolean, p_reason text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare pay public.payments; pl public.plans; start_at timestamptz; end_at timestamptz;
begin
  if not public.is_admin() then raise exception 'admins only'; end if;
  select * into pay from public.payments where id = p_id for update;
  if pay.id is null then raise exception 'not found'; end if;
  if pay.status <> 'pending' then return jsonb_build_object('ok', false, 'reason', 'already ' || pay.status); end if;
  update public.payments set status = case when p_approve then 'approved' else 'rejected' end,
         reject_reason = case when p_approve then null else left(p_reason, 300) end,
         reviewed_by = auth.uid(), reviewed_at = now() where id = p_id;
  if p_approve and pay.kind = 'plan' then
    select * into pl from public.plans where id = pay.plan_id;
    if pl.whole_period then
      start_at := now();
      end_at := greatest(now() + interval '1 day', (coalesce(pay.exam_date, (now() + interval '150 days')::date) + 1)::timestamp at time zone 'Asia/Karachi');
    else
      select greatest(now(), coalesce(max(ends_at), now())) into start_at from public.subscriptions
        where student_id = pay.student_id and plan_id = pay.plan_id and status = 'active';
      end_at := start_at + make_interval(days => pl.period_days * pay.months);
    end if;
    insert into public.subscriptions (student_id, plan_id, starts_at, ends_at, payment_id)
    values (pay.student_id, pay.plan_id, start_at, end_at, pay.id);
    insert into public.notifications (recipient_id, kind, title, body, link)
    values (pay.student_id, 'payment', case when start_at > now() then pl.name || ' plan renewed' else pl.name || case when pl.whole_period then '' else ' plan' end || ' is active' end,
            'Payment confirmed. Active until ' || to_char((end_at - case when pl.whole_period then interval '1 hour' else interval '0' end) at time zone 'Asia/Karachi', 'DD Mon YYYY') || '.', '/portal');
  elsif p_approve and pay.kind = 'teacher_invoice' then
    update public.invoices set status = 'paid', payment_id = pay.id where id = pay.invoice_id;
    update public.teachers set billing_status = 'active' where id = pay.teacher_id
      and not exists (select 1 from public.invoices where teacher_id = pay.teacher_id and status = 'unpaid');
    insert into public.notifications (recipient_id, kind, title, body, link)
    values (pay.teacher_id, 'payment', 'Invoice paid', 'Thank you. Your class stays active.', '/#billing');
  elsif not p_approve then
    insert into public.notifications (recipient_id, kind, title, body, link)
    values (coalesce(pay.student_id, pay.teacher_id), 'payment', 'Payment slip not accepted',
            coalesce(p_reason, 'We could not match this slip. Please send it again or message us on WhatsApp.'), '/portal#billing');
  end if;
  insert into public.audit_log (actor_id, action, target, detail)
  values (auth.uid(), case when p_approve then 'payment.approve' else 'payment.reject' end, p_id::text, jsonb_build_object('reason', p_reason));
  return jsonb_build_object('ok', true);
end $function$
;

CREATE OR REPLACE FUNCTION public.set_role(p_user uuid, p_role text)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare c text;
begin
  if p_role not in ('student', 'teacher', 'admin', 'parent') then raise exception 'bad role'; end if;
  c := case p_role when 'teacher' then 'NXT-' || nextval('public.teacher_code_seq')
                   when 'admin'   then 'NXA-' || nextval('public.admin_code_seq')
                   when 'parent'  then 'NXP-' || nextval('public.parent_code_seq')
                   else 'NX-' || nextval('public.student_code_seq') end;
  update public.profiles set role = p_role, code = c where id = p_user;
  return c;
end $function$
;

CREATE OR REPLACE FUNCTION public.ask_for_demo(p_who text, p_name text, p_phone text, p_detail text DEFAULT NULL::text, p_page text DEFAULT NULL::text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare d text := regexp_replace(coalesce(p_phone, ''), '\D', '', 'g');
begin
  if p_who not in ('student', 'parent', 'teacher') or char_length(trim(p_name)) < 2 or char_length(d) not between 7 and 15 then return false; end if;
  -- same number twice in a day: accept quietly, store nothing. A flood from bots: refuse.
  if exists (select 1 from public.leads where regexp_replace(phone, '\D', '', 'g') = d and created_at > now() - interval '1 day') then return true; end if;
  if (select count(*) from public.leads where created_at > now() - interval '10 minutes') >= 60 then return false; end if;
  insert into public.leads (who, name, phone, detail, page) values (p_who, left(trim(p_name), 80), left(trim(p_phone), 24), left(p_detail, 300), left(p_page, 120));
  insert into public.notifications (recipient_id, kind, title, body, link)
  select id, 'payment', 'New lead: ' || left(trim(p_name), 60), p_who || ', ' || left(trim(p_phone), 24), '/#leads' from public.profiles where role = 'admin' and status = 'active';
  return true;
end $function$
;

-- ===== Part 4: on other tables =====
-- alter table public.notes       add column teacher_id uuid references public.teachers(id) on delete cascade;   -- null = YourExaminer
-- alter table public.assignments add column teacher_id uuid references public.teachers(id) on delete cascade;
-- alter table public.checks      add column teacher_id uuid references public.teachers(id) on delete set null;
-- alter table public.payments    add column teacher_id uuid references public.teachers(id) on delete set null, add column invoice_id bigint;
-- alter table public.plans       add column lectures boolean not null default false;
-- allowed values that included these features: profiles.role 'teacher', plans.audience 'teacher', payments.kind 'teacher_invoice', checks.source 'class', leads.who 'teacher'
-- public.profiles policy profiles_read (SELECT) using ((id = auth.uid()) OR is_admin() OR teaches(id)) with check -
-- storage.objects policy answers_read (SELECT) using ((bucket_id = 'answers'::text) AND (((storage.foldername(name))[1] = (auth.uid())::text) OR is_admin() OR teaches(((storage.foldername(name))[1])::uuid))) with check -
-- public.payments policy pay_read (SELECT) using ((student_id = auth.uid()) OR (teacher_id = auth.uid()) OR is_admin()) with check -
-- public.notes policy notes_members (SELECT) using ((published AND (visibility = 'members'::text) AND (( SELECT e.members_notes FROM entitlement(auth.uid()) e(plan_id, plan_name, source, teacher_id, checks_limit, max_marks, lectures, photo_answers, members_notes, ends_at)) OR teaches_me(teacher_id))) OR (teacher_id = auth.uid()) OR is_admin()) with check -
-- public.notes policy notes_own (ALL) using ((teacher_id = auth.uid()) OR is_admin()) with check (((teacher_id = auth.uid()) AND is_teacher()) OR is_admin())
-- public.checks policy checks_read (SELECT) using ((student_id = auth.uid()) OR is_admin() OR teaches(student_id)) with check -
-- public.check_reviews policy reviews_read (SELECT) using ((reviewer_id = auth.uid()) OR is_admin() OR (EXISTS ( SELECT 1 FROM checks c WHERE ((c.id = check_reviews.check_id) AND ((c.student_id = auth.uid()) OR teaches(c.student_id)))))) with check -
-- storage.objects policy notes_write (INSERT) using - with check ((bucket_id = 'notes'::text) AND (is_admin() OR (is_teacher() AND ((storage.foldername(name))[1] = (auth.uid())::text))))
-- storage.objects policy mnotes_read (SELECT) using ((bucket_id = 'members-notes'::text) AND (is_admin() OR ((storage.foldername(name))[1] = (auth.uid())::text) OR ( SELECT e.members_notes FROM entitlement(auth.uid()) e(plan_id, plan_name, source, teacher_id, checks_limit, max_marks, lectures, photo_answers, members_notes, ends_at)) OR (((storage.foldername(name))[1] ~ '^[0-9a-f-]{36}$'::text) AND teaches_me(((storage.foldername(name))[1])::uuid)))) with check -
-- storage.objects policy mnotes_write (INSERT) using - with check ((bucket_id = 'members-notes'::text) AND (is_admin() OR (is_teacher() AND ((storage.foldername(name))[1] = (auth.uid())::text))))
-- plan row 'academy' (switched off): {"id": "academy", "name": "Academy", "sort": 5, "active": false, "cap_pkr": 300, "tagline": "For teachers and academies.", "audience": "teacher", "features": ["Papers checked for your whole class", "Notes, lectures and set work", "Review and correct any mark", "Class dashboard and progress"], "lectures": true, "max_pages": null, "price_pkr": 0, "price_note": "contact us", "period_days": 30, "whole_period": false, "members_notes": true, "photo_answers": true, "deep_per_month": 10, "checks_per_month": 20, "max_marks_per_check": null}
