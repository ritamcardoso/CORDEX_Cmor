program read_wrfout
! Use external modules for variables and shared subroutines
use datvar_s
use shared_io_subs
use netcdf
!implicit none


! --- Read configuration using shared_io_subs subroutine

call init_cordex_environment

! --- Read Grid Information (Latitude, Longitude) ---

call read_geog

! --- Initialising grid and time counters
nz = 10
nzt = nz + 1
nhours = 24

! Determine starting hour offset
ish = 0
if (yeari /= iniyear) then
    nyr = yeari - iniyear
    loop_year = iniyear
    do iyl = 1, nyr, 1
        if (mod(loop_year, 4) == 0 .and. loop_year /= 2100) then
            yhours = 366 * nhours
        else
            yhours = 365 * nhours
        endif
        ish = ish + yhours
        loop_year = loop_year + 1
    enddo
endif

! Initial padding for start dates
amonthi = pad_int(imonth, 2)
adayi = pad_int(iday, 2)
ahouri = pad_int(ihour, 2)
if (ihour > 0) ish = ish + ihour - 1

! --- Main Processing Loops ---
allocate(outvar_a(nlon, nlat))
allocate(wind10(nlon,nlat))
allocate(u_s(nlon,nlat))
allocate(v_s(nlon,nlat))
allocate(ust(nlon,nlat))
allocate(znt(nlon,nlat))
allocate(wrfv2D(nlon, nlat))

it = 0
do year = yeari, yearf,1

  write(ayear, '(i4)') year
  issh = 0

  ! Compute time length and allocate time sensitive variables
  if (mod(year, 4) == 0 .and. year /= 2100) then
      days = days2
      mydays = 366
  else
      days = days1
      mydays = 365
  endif
  ntime = mydays * nhours

  if (ihour > 0) then
    nhours=nhours-ihour+1
    ntime = ntime - ihour + 1
  endif

  allocate(ttime(ntime))
  allocate(bdtime(2, ntime))
  allocate(outvar_h(nlon, nlat, ntime))

  ! Loop over months
  do month = imonth, nmonths

    ndays = days(month)
    amonth = pad_int(month, 2)

    ! Loop over days
    do day = 1, ndays
      aday = pad_int(day, 2)

      ! Loop over hours
      loop_h: do hour = ihour, nhours-1,1

        ahour = pad_int(hour, 2)

        filename = trim(dir_in)//trim(wrfile)//'_d0'//trim(dom)//'_'//ayear//'-'//amonth//'-'//aday//'_'//ahour//'_00_00'
        infile = trim(filename)

        status = nf90_open(infile, nf90_nowrite, ncid)
        call ncerror(status,'opening '//trim(infile))
!
        if(it == 0)then
          allocate(cosalp(nlon,nlat))
          allocate(sinalp(nlon,nlat))
!
          status=nf90_inq_varid(ncid,'COSALPHA',varid)
          call ncerror(status,'getting var id COSALPHA in '//trim(infile))
!
          status=nf90_get_var(ncid,varid,cosalp,(/xoffset,yoffset/),(/nlon,nlat/),(/1,1/))
          call ncerror(status,'reading COSALPHA from '//trim(infile))
!
          status=nf90_inq_varid(ncid,'SINALPHA',varid)
          call ncerror(status,'getting var id SINALPHA in '//trim(infile))
!
          status=nf90_get_var(ncid,varid,sinalp,(/xoffset,yoffset/),(/nlon,nlat/),(/1,1/))
          call ncerror(status,'reading SINALPHA from '//trim(infile))
          it=it+1
!
        endif
!
        ! Read wrf var
!
        status=nf90_inq_varid(ncid,'U10',varid)
        call ncerror(status,'getting var id U10 in '//trim(infile))

        status=nf90_get_var(ncid,varid,u_s,(/xoffset,yoffset/),(/nlon,nlat/),(/1,1/))
        call ncerror(status,'reading U10 from '//trim(infile))
!
        status=nf90_inq_varid(ncid,'V10',varid)
        call ncerror(status,'getting var id V10 in '//trim(infile))

        status=nf90_get_var(ncid,varid,v_s,(/xoffset,yoffset/),(/nlon,nlat/),(/1,1/))
        call ncerror(status,'reading V10 from '//trim(infile))
!
        status=nf90_inq_varid(ncid,'UST',varid)
        call ncerror(status,'getting var id UST in '//trim(infile))

        status=nf90_get_var(ncid,varid,ust,(/xoffset,yoffset/),(/nlon,nlat/),(/1,1/))
        call ncerror(status,'reading UST from '//trim(infile))
!
! ZNT (WRF's own roughness length, as the deprecated RCM_sfc_rough): used where the
! formula below has no answer. Optional: without it those points are missing.
        status=nf90_inq_varid(ncid,'ZNT',varid)
        z0_znt = (status == nf90_noerr)
        if (z0_znt) then
          status=nf90_get_var(ncid,varid,znt,(/xoffset,yoffset/),(/nlon,nlat/),(/1,1/))
          call ncerror(status,'reading ZNT from '//trim(infile))
        elseif (.not. z0_warned) then
          write(*,*) 'RCM_sfc_z0: no ZNT in '//trim(infile)//': points with U10 = 0 or UST = 0 are missing'
          z0_warned = .true.
        endif
!
        status=nf90_close(ncid)
        call ncerror(status,'closing '//trim(infile))
!
        wind10(:,:)=sqrt(u_s(:,:)**2+v_s(:,:)**2)
! neutral log law at 10 m: z0 = 10 exp(-k U10 / u*), k = 0.4. With UST = 0 it is undefined
! (NaN for U10 = 0, 0 otherwise) and with U10 = 0 it gives 10 m: there ZNT is written.
        do iy = 1, nlat
          do ix = 1, nlon
            if (ust(ix,iy) > 0. .and. wind10(ix,iy) > 0.) then
              wrfv2D(ix,iy) = 10./exp(0.4*wind10(ix,iy)/ust(ix,iy))
            elseif (z0_znt) then
              wrfv2D(ix,iy) = znt(ix,iy)
            else
              wrfv2D(ix,iy) = huge_val
            endif
          enddo
        enddo

        ish = ish + 1
        issh = issh + 1
        ttime(issh) = float(ish) - 1
        bdtime(1, issh) = ish - 1
        bdtime(2, issh) = ish

        where (wrfv2D < huge_val)                  ! 1e-6 m: z0 over sea is 1e-5 to 1e-3 m
          outvar_h(:,:,issh) = real(nint(1.d6*wrfv2D, 8)/1.d6)
        elsewhere
          outvar_h(:,:,issh) = huge_val
        end where

      enddo loop_h    ! end hour
!
      ihour=0
      nhours=24
!
    enddo             ! end day
  enddo               ! end month

  ! Write annual output using shared subroutine
  write(ayearf, '(i4)') year
  write(ayeari, '(i4)') year

  call write_output

enddo

contains
!
!----------------------------------------------------------------------------------------------------
!
subroutine write_output
! Logic to prepare filenames and call NetCDF writer
use datvar_s
use shared_io_subs
use netcdf

amonthf = pad_int(month-1, 2)
adayf = pad_int(day-1, 2)
ahourf = pad_int(hour-1, 2)

freq='1hr'
frequency=trim(adjustl(freq))

! Create output filename based on metadata
outfile=trim(dir_out)//trim(vaid)//trim(outdom)//trim(freq)//'_'//trim(time_label(ttime(1),ttime(ntime)))//'.nc'
fnameout=trim(adjustl(outfile))

if (factor /= 0.) outvar_h = outvar_h * factor

call date_and_time(date,times,zone,values)
!
!Values    1    2    3      4       5     6      7       8
!Meaning Year Month Day Time_zone  Hour Minute Second  Millisecond
!                       offset(min)
!
write(yyyy,'(i4)')values(1)
mm = pad_int(values(2), 2)
dd = pad_int(values(3), 2)
hh = pad_int(values(5), 2)
mn = pad_int(values(6), 2)
ss = pad_int(values(7), 2)

cdate=yyyy//'-'//mm//'-'//dd//'-T'//hh//':'//mn//':'//ss//'Z'
creationdate=cdate(1:len_trim(cdate))
!
! Call the shared NetCDF writer from shared_io_subs
!
call write_netcdf_rtime_3d(outvar_h, ntime, ttime, bdtime)

deallocate(ttime)
deallocate(bdtime)
deallocate(outvar_h)

end subroutine write_output


end program read_wrfout
